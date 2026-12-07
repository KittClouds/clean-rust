//! Binary ABI Decoders, Encoders, Byte Reconciliation, and Portable Generation Contract (`DV7CAP01`, `DVEKGEN1`, `DVRVGEN2`).
//!
//! Preserves exact lossless semantics across:
//! - `DV7CAP01`: DV VII composed 3-namespace capsule (`U_base = 15,343`, `L_RF3 = 10,465`, `L_RF1 = 9,315`)
//!   with raw 32-byte FIPS 180-4 SHA-256 trailer (`877,512` bytes on disk vs `878,112` ledger = `-600` bytes).
//! - `DVEKGEN1`: DV-EK-01 6-channel portable generation (`U_base = 15,343`, `f64` `w_u` & biases, `BC3`)
//!   with 64-byte ASCII lowercase hex SHA-256 trailer (`552,717` bytes on disk).
//! - `DVRVGEN2`: Unified versioned successor ABI (`PortableRendezvousGenV2`) supporting lossless representation
//!   of both `DV7CAP01` and `DVEKGEN1`, strict fail-closed validation, and unforgeable runtime parity tracking.

use std::collections::BTreeSet;
use std::fmt;
use std::path::Path;

use crate::head_abi::{ComposedCapsule, HeadSpecificConfig, HeadSpecificUniverse};
use crate::learners_m1::{CalibratedPolicy, PairwiseBoundaryCompat};
use crate::sha256;

pub const DV7_MAGIC: &[u8; 8] = b"DV7CAP01";
pub const DVEK_MAGIC: &[u8; 8] = b"DVEKGEN1";
pub const DVRV_MAGIC: &[u8; 8] = b"DVRVGEN2";

pub const DVEK_FORMAT_VERSION: u32 = 1;
pub const DVEK_FEATURE_ABI_VERSION: u32 = 1;
pub const DVRV_FORMAT_VERSION: u32 = 2;
pub const DVRV_FEATURE_ABI_VERSION: u32 = 2;

pub const DV7_EXPECTED_BASE_DIM: usize = 15_343;
pub const DV7_EXPECTED_RF3_DIM: usize = 10_465;
pub const DV7_EXPECTED_RF1_DIM: usize = 9_315;
pub const DV7_EXPECTED_TOTAL_KEYS: usize = 35_123;
pub const DV7_FROZEN_ACTUAL_BYTES: usize = 877_512;
pub const DV7_FROZEN_LEDGER_BYTES: usize = 878_112;
pub const DV7_FROZEN_LEDGER_DELTA_BYTES: isize = -600;

/// Actionable fail-closed ABI decoding and validation error.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum AbiError {
    BufferTooShort {
        format: &'static str,
        expected_min: usize,
        actual: usize,
    },
    InvalidMagic {
        expected: String,
        actual: [u8; 8],
    },
    UnsupportedVersion {
        format: &'static str,
        version: u32,
    },
    UnsupportedFeatureAbi {
        format: &'static str,
        version: u32,
    },
    InvalidChecksumUtf8(String),
    ChecksumMismatch {
        format: &'static str,
        expected: String,
        actual: String,
    },
    UnexpectedEof {
        field: &'static str,
        offset: usize,
        needed: usize,
        available: usize,
    },
    PayloadLengthMismatch {
        format: &'static str,
        expected: usize,
        actual: usize,
    },
    TrailingBytes {
        format: &'static str,
        expected_end: usize,
        actual_end: usize,
    },
    InvalidUtf8 {
        field: &'static str,
    },
    NonFiniteFloat {
        field: &'static str,
        index: Option<usize>,
    },
    InvalidThreshold {
        field: &'static str,
        bits: u64,
    },
    DimensionMismatch {
        field: &'static str,
        expected: usize,
        actual: usize,
    },
    EmptyBaseUniverse,
    UnsortedOrDuplicateKey {
        namespace: &'static str,
        index: usize,
        prev_key: u64,
        key: u64,
    },
    DuplicateKey {
        namespace: &'static str,
        key: u64,
    },
    OverlappingNamespaces {
        left: &'static str,
        right: &'static str,
        overlap_count: usize,
    },
    InvalidOriginCode(u8),
    InvalidBoundaryCode(u8),
    InvalidPrecisionCode(u8),
    IoError(String),
}

impl fmt::Display for AbiError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::BufferTooShort {
                format,
                expected_min,
                actual,
            } => write!(
                f,
                "{format} buffer too short: need >= {expected_min} bytes, got {actual}"
            ),
            Self::InvalidMagic { expected, actual } => write!(
                f,
                "invalid magic: expected {expected}, got {:02x?}",
                actual
            ),
            Self::UnsupportedVersion { format, version } => {
                write!(f, "unsupported {format} format version: {version}")
            }
            Self::UnsupportedFeatureAbi { format, version } => {
                write!(f, "unsupported {format} feature ABI version: {version}")
            }
            Self::InvalidChecksumUtf8(msg) => {
                write!(f, "invalid ASCII hex checksum trailer: {msg}")
            }
            Self::ChecksumMismatch {
                format,
                expected,
                actual,
            } => write!(
                f,
                "{format} SHA-256 integrity mismatch: expected {expected}, actual {actual}"
            ),
            Self::UnexpectedEof {
                field,
                offset,
                needed,
                available,
            } => write!(
                f,
                "unexpected EOF reading {field} at offset {offset}: needed {needed} bytes, {available} available"
            ),
            Self::PayloadLengthMismatch {
                format,
                expected,
                actual,
            } => write!(
                f,
                "{format} payload size mismatch: header implies {expected} bytes, body has {actual} bytes"
            ),
            Self::TrailingBytes {
                format,
                expected_end,
                actual_end,
            } => write!(
                f,
                "{format} trailing unparsed bytes: parsed to {expected_end}, body ends at {actual_end}"
            ),
            Self::InvalidUtf8 { field } => write!(f, "invalid UTF-8 in field {field}"),
            Self::NonFiniteFloat { field, index } => match index {
                Some(i) => write!(f, "non-finite float (NaN/Inf) in {field}[{i}]"),
                None => write!(f, "non-finite float (NaN/Inf) in {field}"),
            },
            Self::InvalidThreshold { field, bits } => {
                write!(
                    f,
                    "invalid threshold {field}: {} (raw bits 0x{bits:016x})",
                    f64::from_bits(*bits)
                )
            }
            Self::DimensionMismatch {
                field,
                expected,
                actual,
            } => write!(
                f,
                "dimension mismatch for {field}: expected {expected}, actual {actual}"
            ),
            Self::EmptyBaseUniverse => write!(f, "base feature universe must not be empty"),
            Self::UnsortedOrDuplicateKey {
                namespace,
                index,
                prev_key,
                key,
            } => write!(
                f,
                "{namespace} key table not strictly sorted at index {index}: prev={prev_key:#x}, key={key:#x}"
            ),
            Self::DuplicateKey { namespace, key } => {
                write!(f, "duplicate key in {namespace}: {key:#x}")
            }
            Self::OverlappingNamespaces {
                left,
                right,
                overlap_count,
            } => write!(
                f,
                "feature namespaces {left} and {right} are not disjoint ({overlap_count} shared keys)"
            ),
            Self::InvalidOriginCode(c) => write!(f, "invalid origin pipeline code: {c}"),
            Self::InvalidBoundaryCode(c) => write!(f, "invalid boundary policy code: {c}"),
            Self::InvalidPrecisionCode(c) => write!(f, "invalid weight precision code: {c}"),
            Self::IoError(msg) => write!(f, "I/O error: {msg}"),
        }
    }
}

impl std::error::Error for AbiError {}

/// Exact byte-by-byte breakdown of a `DV7CAP01` capsule reconciled against `STATE-EXPENDITURE-LEDGER.json`.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct CapsuleByteBreakdown {
    pub magic_bytes: usize,
    pub header_fields_bytes: usize,
    pub header_total_bytes: usize,
    pub base_key_table_bytes: usize,
    pub rf3_key_table_bytes: usize,
    pub rf1_key_table_bytes: usize,
    pub w_e_weights_bytes: usize,
    pub b_e_bytes: usize,
    pub w_t_weights_bytes: usize,
    pub b_t_bytes: usize,
    pub w_u_weights_bytes: usize,
    pub b_u_bytes: usize,
    pub cal_and_thresholds_bytes: usize,
    pub sha256_trailer_bytes: usize,
    pub actual_total_bytes: usize,
    /// Ledger `w_u_onto_f32_bytes` (`len * 4 + 12`) vs actual (`len * 4 + 4`): `-8` bytes.
    pub ledger_w_u_delta: isize,
    /// Ledger `boundary_and_cal_bytes` (`64 + 128 = 192`) vs actual (`5 * 8 = 40`): `-152` bytes.
    pub ledger_boundary_cal_delta: isize,
    /// Ledger `provenance_bytes` (`512`) vs actual (`40B header + 32B SHA-256 = 72`): `-440` bytes.
    pub ledger_provenance_delta: isize,
    pub ledger_reported_bytes: usize,
    pub total_ledger_delta: isize,
}

impl CapsuleByteBreakdown {
    pub fn sum_actual_components(&self) -> usize {
        self.header_total_bytes
            + self.base_key_table_bytes
            + self.rf3_key_table_bytes
            + self.rf1_key_table_bytes
            + self.w_e_weights_bytes
            + self.b_e_bytes
            + self.w_t_weights_bytes
            + self.b_t_bytes
            + self.w_u_weights_bytes
            + self.b_u_bytes
            + self.cal_and_thresholds_bytes
            + self.sha256_trailer_bytes
    }

    pub fn is_exact_reconciled(&self) -> bool {
        self.sum_actual_components() == self.actual_total_bytes
            && (self.actual_total_bytes as isize - self.ledger_reported_bytes as isize)
                == self.total_ledger_delta
            && (self.ledger_w_u_delta
                + self.ledger_boundary_cal_delta
                + self.ledger_provenance_delta)
                == self.total_ledger_delta
    }
}

/// Lossless bounds-checked reader/writer and validator for DV VII `DV7CAP01` binary capsules.
#[derive(Clone, Debug)]
pub struct Dv7CapsuleV1 {
    pub cfg: HeadSpecificConfig,
    pub min_df_ext: u32,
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
    pub file_sha256_hex: String,
    pub raw_byte_len: usize,
}

impl Dv7CapsuleV1 {
    pub fn from_file(path: &Path) -> Result<Self, AbiError> {
        let bytes = std::fs::read(path)
            .map_err(|e| AbiError::IoError(format!("read {}: {e}", path.display())))?;
        Self::from_bytes(&bytes)
    }

    pub fn from_bytes(bytes: &[u8]) -> Result<Self, AbiError> {
        const MIN_LEN: usize = 8 + 8 * 4 + 4 + 16 + 4 + 40 + 32; // header(40) + biases(24) + cals(40) + sha(32) = 136
        if bytes.len() < 8 {
            return Err(AbiError::BufferTooShort {
                format: "DV7CAP01",
                expected_min: MIN_LEN,
                actual: bytes.len(),
            });
        }
        let mut magic = [0u8; 8];
        magic.copy_from_slice(&bytes[..8]);
        if &magic != DV7_MAGIC {
            return Err(AbiError::InvalidMagic {
                expected: "DV7CAP01".to_string(),
                actual: magic,
            });
        }
        if bytes.len() < MIN_LEN {
            return Err(AbiError::BufferTooShort {
                format: "DV7CAP01",
                expected_min: MIN_LEN,
                actual: bytes.len(),
            });
        }

        let body_len = bytes.len() - 32;
        let body = &bytes[..body_len];
        let expected_sha_slice = &bytes[body_len..];
        let actual_sha = sha256::digest(body);
        if actual_sha.as_slice() != expected_sha_slice {
            let mut exp = [0u8; 32];
            exp.copy_from_slice(expected_sha_slice);
            return Err(AbiError::ChecksumMismatch {
                format: "DV7CAP01",
                expected: sha256::hex(&exp),
                actual: sha256::hex(&actual_sha),
            });
        }
        let file_sha256_hex = sha256::digest_hex(bytes);

        let mut c = Cursor::new(body, 8);
        let flags = c.read_u32("flags")?;
        let cfg = HeadSpecificConfig {
            adm_rf3: (flags & 1) != 0,
            typ_rf1: (flags & 2) != 0,
            onto_rf1: (flags & 4) != 0,
            use_bc1: (flags & 8) != 0,
            use_u4: (flags & 16) != 0,
            use_deferral: (flags & 32) != 0,
        };
        let min_df_ext = c.read_u32("min_df_ext")?;
        let n_base = c.read_u32("n_base")? as usize;
        let n_rf3 = c.read_u32("n_rf3")? as usize;
        let n_rf1 = c.read_u32("n_rf1")? as usize;
        let n_we = c.read_u32("n_we")? as usize;
        let n_wt = c.read_u32("n_wt")? as usize;
        let n_wu = c.read_u32("n_wu")? as usize;

        // Checked payload size computation BEFORE any vector allocation (prevents OOM on corrupt headers).
        let expected_body_len = 40usize
            .checked_add(
                n_base
                    .checked_add(n_rf3)
                    .and_then(|s| s.checked_add(n_rf1))
                    .and_then(|s| s.checked_mul(8))
                    .ok_or(AbiError::PayloadLengthMismatch {
                        format: "DV7CAP01",
                        expected: usize::MAX,
                        actual: body_len,
                    })?,
            )
            .and_then(|s| s.checked_add(n_we.checked_mul(4)?))
            .and_then(|s| s.checked_add(4))
            .and_then(|s| s.checked_add(n_wt.checked_mul(16)?))
            .and_then(|s| s.checked_add(16))
            .and_then(|s| s.checked_add(n_wu.checked_mul(4)?))
            .and_then(|s| s.checked_add(4 + 40))
            .ok_or(AbiError::PayloadLengthMismatch {
                format: "DV7CAP01",
                expected: usize::MAX,
                actual: body_len,
            })?;

        if expected_body_len != body_len {
            return Err(AbiError::PayloadLengthMismatch {
                format: "DV7CAP01",
                expected: expected_body_len,
                actual: body_len,
            });
        }

        let mut base_keys = Vec::with_capacity(n_base);
        for _ in 0..n_base {
            base_keys.push(c.read_u64("base_keys")?);
        }
        let mut rf3_keys = Vec::with_capacity(n_rf3);
        for _ in 0..n_rf3 {
            rf3_keys.push(c.read_u64("rf3_keys")?);
        }
        let mut rf1_keys = Vec::with_capacity(n_rf1);
        for _ in 0..n_rf1 {
            rf1_keys.push(c.read_u64("rf1_keys")?);
        }
        let mut w_e = Vec::with_capacity(n_we);
        for _ in 0..n_we {
            w_e.push(c.read_f32("w_e")?);
        }
        let b_e = c.read_f32("b_e")?;
        let mut w_t = Vec::with_capacity(n_wt);
        for _ in 0..n_wt {
            w_t.push([
                c.read_f32("w_t")?,
                c.read_f32("w_t")?,
                c.read_f32("w_t")?,
                c.read_f32("w_t")?,
            ]);
        }
        let b_t = [
            c.read_f32("b_t")?,
            c.read_f32("b_t")?,
            c.read_f32("b_t")?,
            c.read_f32("b_t")?,
        ];
        let mut w_u = Vec::with_capacity(n_wu);
        for _ in 0..n_wu {
            w_u.push(c.read_f32("w_u")?);
        }
        let b_u = c.read_f32("b_u")?;
        let cal_scale = c.read_f64("cal_scale")?;
        let cal_shift = c.read_f64("cal_shift")?;
        let tau_exist = c.read_f64("tau_exist")?;
        let tau_u = c.read_f64("tau_u")?;
        let tau_defer = c.read_f64("tau_defer")?;

        if c.pos != body_len {
            return Err(AbiError::TrailingBytes {
                format: "DV7CAP01",
                expected_end: c.pos,
                actual_end: body_len,
            });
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
            file_sha256_hex,
            raw_byte_len: bytes.len(),
        };
        cap.validate()?;
        Ok(cap)
    }

    pub fn validate(&self) -> Result<(), AbiError> {
        if self.base_keys.is_empty() {
            return Err(AbiError::EmptyBaseUniverse);
        }
        let dim_base = self.base_keys.len();
        let expected_adm = dim_base + if self.cfg.adm_rf3 { self.rf3_keys.len() } else { 0 };
        let expected_typ = dim_base + if self.cfg.typ_rf1 { self.rf1_keys.len() } else { 0 };
        let expected_onto = dim_base + if self.cfg.onto_rf1 { self.rf1_keys.len() } else { 0 };

        if self.w_e.len() != expected_adm {
            return Err(AbiError::DimensionMismatch {
                field: "w_e",
                expected: expected_adm,
                actual: self.w_e.len(),
            });
        }
        if self.w_t.len() != expected_typ {
            return Err(AbiError::DimensionMismatch {
                field: "w_t",
                expected: expected_typ,
                actual: self.w_t.len(),
            });
        }
        if self.w_u.len() != expected_onto {
            return Err(AbiError::DimensionMismatch {
                field: "w_u",
                expected: expected_onto,
                actual: self.w_u.len(),
            });
        }

        check_strictly_sorted("U_base", &self.base_keys)?;
        check_strictly_sorted("L_RF3", &self.rf3_keys)?;
        check_strictly_sorted("L_RF1", &self.rf1_keys)?;
        check_sorted_disjoint("U_base", &self.base_keys, "L_RF3", &self.rf3_keys)?;
        check_sorted_disjoint("U_base", &self.base_keys, "L_RF1", &self.rf1_keys)?;
        check_sorted_disjoint("L_RF3", &self.rf3_keys, "L_RF1", &self.rf1_keys)?;

        for (i, &v) in self.w_e.iter().enumerate() {
            if !v.is_finite() {
                return Err(AbiError::NonFiniteFloat {
                    field: "w_e",
                    index: Some(i),
                });
            }
        }
        if !self.b_e.is_finite() {
            return Err(AbiError::NonFiniteFloat {
                field: "b_e",
                index: None,
            });
        }
        for (i, row) in self.w_t.iter().enumerate() {
            for &v in row {
                if !v.is_finite() {
                    return Err(AbiError::NonFiniteFloat {
                        field: "w_t",
                        index: Some(i),
                    });
                }
            }
        }
        for (i, &v) in self.b_t.iter().enumerate() {
            if !v.is_finite() {
                return Err(AbiError::NonFiniteFloat {
                    field: "b_t",
                    index: Some(i),
                });
            }
        }
        for (i, &v) in self.w_u.iter().enumerate() {
            if !v.is_finite() {
                return Err(AbiError::NonFiniteFloat {
                    field: "w_u",
                    index: Some(i),
                });
            }
        }
        if !self.b_u.is_finite() {
            return Err(AbiError::NonFiniteFloat {
                field: "b_u",
                index: None,
            });
        }

        for (field, val) in [
            ("cal_scale", self.cal_scale),
            ("cal_shift", self.cal_shift),
            ("tau_exist", self.tau_exist),
            ("tau_u", self.tau_u),
            ("tau_defer", self.tau_defer),
        ] {
            if !val.is_finite() {
                return Err(AbiError::NonFiniteFloat { field, index: None });
            }
        }
        if !(0.0..=1.0).contains(&self.tau_exist) {
            return Err(AbiError::InvalidThreshold {
                field: "tau_exist",
                bits: self.tau_exist.to_bits(),
            });
        }
        if !(0.0..=1.0).contains(&self.tau_u) {
            return Err(AbiError::InvalidThreshold {
                field: "tau_u",
                bits: self.tau_u.to_bits(),
            });
        }
        if !(0.0..=1.0).contains(&self.tau_defer) {
            return Err(AbiError::InvalidThreshold {
                field: "tau_defer",
                bits: self.tau_defer.to_bits(),
            });
        }
        Ok(())
    }

    pub fn to_bytes(&self) -> Vec<u8> {
        let mut buf = Vec::with_capacity(self.capsule_byte_breakdown().actual_total_bytes);
        buf.extend_from_slice(DV7_MAGIC);
        let flags: u32 = (self.cfg.adm_rf3 as u32)
            | ((self.cfg.typ_rf1 as u32) << 1)
            | ((self.cfg.onto_rf1 as u32) << 2)
            | ((self.cfg.use_bc1 as u32) << 3)
            | ((self.cfg.use_u4 as u32) << 4)
            | ((self.cfg.use_deferral as u32) << 5);
        buf.extend_from_slice(&flags.to_le_bytes());
        buf.extend_from_slice(&self.min_df_ext.to_le_bytes());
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

    /// Exact byte-by-byte accounting reconciling actual `.dv7cap` bytes vs `StateAccounting` ledger.
    pub fn capsule_byte_breakdown(&self) -> CapsuleByteBreakdown {
        let base_key_table_bytes = self.base_keys.len() * 8;
        let rf3_key_table_bytes = self.rf3_keys.len() * 8;
        let rf1_key_table_bytes = self.rf1_keys.len() * 8;
        let w_e_weights_bytes = self.w_e.len() * 4;
        let b_e_bytes = 4;
        let w_t_weights_bytes = self.w_t.len() * 16;
        let b_t_bytes = 16;
        let w_u_weights_bytes = self.w_u.len() * 4;
        let b_u_bytes = 4;
        let cal_and_thresholds_bytes = 40;
        let header_total_bytes = 40;
        let sha256_trailer_bytes = 32;

        let actual_total_bytes = header_total_bytes
            + base_key_table_bytes
            + rf3_key_table_bytes
            + rf1_key_table_bytes
            + w_e_weights_bytes
            + b_e_bytes
            + w_t_weights_bytes
            + b_t_bytes
            + w_u_weights_bytes
            + b_u_bytes
            + cal_and_thresholds_bytes
            + sha256_trailer_bytes;

        // StateAccounting in `src/head_abi.rs` computes:
        //   w_u_bytes = w_u.len()*4 + 12 (vs actual +4 => -8B)
        //   boundary_and_cal_bytes = 64 + 128 = 192 (vs actual 40 => -152B)
        //   provenance_bytes = 512 (vs actual 40B header + 32B sha256 = 72 => -440B)
        let ledger_reported_bytes = base_key_table_bytes
            + (if self.cfg.adm_rf3 { rf3_key_table_bytes } else { 0 })
            + (if self.cfg.typ_rf1 || self.cfg.onto_rf1 {
                rf1_key_table_bytes
            } else {
                0
            })
            + (w_e_weights_bytes + 4)
            + (w_t_weights_bytes + 16)
            + (w_u_weights_bytes + 12)
            + 192
            + 512;

        let ledger_w_u_delta = (b_u_bytes as isize) - 12; // -8
        let ledger_boundary_cal_delta = (cal_and_thresholds_bytes as isize) - 192; // -152
        let ledger_provenance_delta =
            ((header_total_bytes + sha256_trailer_bytes) as isize) - 512; // -440
        let total_ledger_delta = (actual_total_bytes as isize) - (ledger_reported_bytes as isize);

        CapsuleByteBreakdown {
            magic_bytes: 8,
            header_fields_bytes: 32,
            header_total_bytes,
            base_key_table_bytes,
            rf3_key_table_bytes,
            rf1_key_table_bytes,
            w_e_weights_bytes,
            b_e_bytes,
            w_t_weights_bytes,
            b_t_bytes,
            w_u_weights_bytes,
            b_u_bytes,
            cal_and_thresholds_bytes,
            sha256_trailer_bytes,
            actual_total_bytes,
            ledger_w_u_delta,
            ledger_boundary_cal_delta,
            ledger_provenance_delta,
            ledger_reported_bytes,
            total_ledger_delta,
        }
    }

    pub fn namespace_sha256_hex(&self) -> (String, String, String) {
        (
            hash_u64_le(&self.base_keys),
            hash_u64_le(&self.rf3_keys),
            hash_u64_le(&self.rf1_keys),
        )
    }

    pub fn to_head_specific_universe_and_capsule(&self) -> (HeadSpecificUniverse, ComposedCapsule) {
        let univ = HeadSpecificUniverse::from_raw_key_vecs(
            self.base_keys.clone(),
            self.rf3_keys.clone(),
            self.rf1_keys.clone(),
            self.min_df_ext as usize,
        );
        let cap = ComposedCapsule {
            name: "DV7_FROZEN_COMPOSED".to_string(),
            cfg: self.cfg,
            dim_base: univ.dim_base,
            dim_adm: univ.dim_adm(self.cfg.adm_rf3),
            dim_typ: univ.dim_typ(self.cfg.typ_rf1),
            dim_onto: univ.dim_onto(self.cfg.onto_rf1),
            w_e: self.w_e.clone(),
            b_e: self.b_e,
            w_t: self.w_t.clone(),
            b_t: self.b_t,
            w_u: self.w_u.clone(),
            b_u: self.b_u,
            cal_scale: self.cal_scale,
            cal_shift: self.cal_shift,
            tau_exist: self.tau_exist,
            tau_u: self.tau_u,
            tau_defer: self.tau_defer,
        };
        (univ, cap)
    }
}

/// Lossless bounds-checked reader/writer and validator for DV-EK-01 `DVEKGEN1` 6-channel generations.
#[derive(Clone)]
pub struct DvEkGen1 {
    pub version: u32,
    pub feature_abi_version: u32,
    pub origin_tag: String,
    /// Untrusted self-reported boolean from the file header. Never grants parity verification!
    pub self_reported_parity_flag: bool,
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
    pub trailer_sha256_hex: String,
    pub file_sha256_hex: String,
    pub raw_byte_len: usize,
}

impl fmt::Debug for DvEkGen1 {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("DvEkGen1")
            .field("version", &self.version)
            .field("feature_abi_version", &self.feature_abi_version)
            .field("origin_tag", &self.origin_tag)
            .field("self_reported_parity_flag", &self.self_reported_parity_flag)
            .field("keys_len", &self.keys.len())
            .field("bias_e", &self.bias_e)
            .field("tau_u", &self.tau_u)
            .field("bc3.bias", &self.bc3.bias)
            .field("bc3.suppress_threshold", &self.bc3.suppress_threshold)
            .field("file_sha256_hex", &self.file_sha256_hex)
            .finish()
    }
}

impl DvEkGen1 {
    pub fn from_file(path: &Path) -> Result<Self, AbiError> {
        let bytes = std::fs::read(path)
            .map_err(|e| AbiError::IoError(format!("read {}: {e}", path.display())))?;
        Self::from_bytes(&bytes)
    }

    pub fn from_bytes(bytes: &[u8]) -> Result<Self, AbiError> {
        const MIN_LEN: usize = 8 + 64;
        if bytes.len() < MIN_LEN {
            return Err(AbiError::BufferTooShort {
                format: "DVEKGEN1",
                expected_min: MIN_LEN,
                actual: bytes.len(),
            });
        }
        let mut magic = [0u8; 8];
        magic.copy_from_slice(&bytes[..8]);
        if &magic != DVEK_MAGIC {
            return Err(AbiError::InvalidMagic {
                expected: "DVEKGEN1".to_string(),
                actual: magic,
            });
        }

        let body_len = bytes.len() - 64;
        let expected_hex = std::str::from_utf8(&bytes[body_len..])
            .map_err(|e| AbiError::InvalidChecksumUtf8(e.to_string()))?;
        let actual_hex = sha256::hex(&sha256::digest(&bytes[..body_len]));
        if actual_hex != expected_hex {
            return Err(AbiError::ChecksumMismatch {
                format: "DVEKGEN1",
                expected: expected_hex.to_string(),
                actual: actual_hex,
            });
        }
        let file_sha256_hex = sha256::digest_hex(bytes);

        let body = &bytes[..body_len];
        let mut c = Cursor::new(body, 8);
        let version = c.read_u32("version")?;
        if version != DVEK_FORMAT_VERSION {
            return Err(AbiError::UnsupportedVersion {
                format: "DVEKGEN1",
                version,
            });
        }
        let feature_abi_version = c.read_u32("feature_abi_version")?;
        if feature_abi_version != DVEK_FEATURE_ABI_VERSION {
            return Err(AbiError::UnsupportedFeatureAbi {
                format: "DVEKGEN1",
                version: feature_abi_version,
            });
        }
        let origin_tag = c.read_string("origin_tag")?;
        let self_reported_parity_flag = c.read_u8("parity_verified")? != 0;
        let base_vocab_len = c.read_u32("base_vocab_len")?;
        let lane_mask_bits = c.read_u16("lane_mask_bits")?;
        let ext_cfg_flags = c.read_u8("ext_cfg_flags")?;
        let n = c.read_u64("n_keys")? as usize;

        // Bounds check before allocating `n * 36` entry table.
        let min_table_bytes = n.checked_mul(36).ok_or(AbiError::PayloadLengthMismatch {
            format: "DVEKGEN1",
            expected: usize::MAX,
            actual: body_len,
        })?;
        if c.remaining() < min_table_bytes {
            return Err(AbiError::UnexpectedEof {
                field: "entry_table",
                offset: c.pos,
                needed: min_table_bytes,
                available: c.remaining(),
            });
        }

        let mut keys = Vec::with_capacity(n);
        let mut w_e = Vec::with_capacity(n);
        let mut w_t = Vec::with_capacity(n);
        let mut w_u = Vec::with_capacity(n);
        for _ in 0..n {
            keys.push(c.read_u64("keys")?);
            w_e.push(c.read_f32("w_e")?);
            let t0 = c.read_f32("w_t")?;
            let t1 = c.read_f32("w_t")?;
            let t2 = c.read_f32("w_t")?;
            let t3 = c.read_f32("w_t")?;
            w_t.push([t0, t1, t2, t3]);
            w_u.push(c.read_f64("w_u")?);
        }

        let bias_e = c.read_f64("bias_e")?;
        let bias_t = [
            c.read_f64("bias_t")?,
            c.read_f64("bias_t")?,
            c.read_f64("bias_t")?,
            c.read_f64("bias_t")?,
        ];
        let bias_u = c.read_f64("bias_u")?;
        let tau_u = c.read_f64("tau_u")?;

        let cal_name = c.read_string("cal.name")?;
        let scale = c.read_f64("cal.scale")?;
        let shift = c.read_f64("cal.shift")?;
        let tau_exist = c.read_f64("cal.tau_exist")?;
        let tau_type = c.read_f64("cal.tau_type")?;
        let min_feature_support_ratio = c.read_f64("cal.min_feature_support_ratio")?;
        let mut group_taus = [0.5; 4];
        let mut group_counts = [0usize; 4];
        for j in 0..4 {
            group_taus[j] = c.read_f64("cal.group_taus")?;
            group_counts[j] = c.read_u64("cal.group_counts")? as usize;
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
        for wp in &mut w_pair {
            *wp = c.read_f64("bc3.w_pair")?;
        }
        let bc_bias = c.read_f64("bc3.bias")?;
        let suppress_threshold = c.read_f64("bc3.suppress_threshold")?;
        let bc3 = PairwiseBoundaryCompat {
            w_pair,
            bias: bc_bias,
            suppress_threshold,
        };

        if c.pos != body_len {
            return Err(AbiError::TrailingBytes {
                format: "DVEKGEN1",
                expected_end: c.pos,
                actual_end: body_len,
            });
        }

        let gen = Self {
            version,
            feature_abi_version,
            origin_tag,
            self_reported_parity_flag,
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
            trailer_sha256_hex: actual_hex,
            file_sha256_hex,
            raw_byte_len: bytes.len(),
        };
        gen.validate()?;
        Ok(gen)
    }

    pub fn validate(&self) -> Result<(), AbiError> {
        if self.keys.is_empty() {
            return Err(AbiError::EmptyBaseUniverse);
        }
        let n = self.keys.len();
        if self.w_e.len() != n {
            return Err(AbiError::DimensionMismatch {
                field: "w_e",
                expected: n,
                actual: self.w_e.len(),
            });
        }
        if self.w_t.len() != n {
            return Err(AbiError::DimensionMismatch {
                field: "w_t",
                expected: n,
                actual: self.w_t.len(),
            });
        }
        if self.w_u.len() != n {
            return Err(AbiError::DimensionMismatch {
                field: "w_u",
                expected: n,
                actual: self.w_u.len(),
            });
        }

        // Preserve exact native FID order (DVEKGEN1 keys may be unsorted) while checking uniqueness.
        let mut seen = BTreeSet::new();
        for &k in &self.keys {
            if !seen.insert(k) {
                return Err(AbiError::DuplicateKey {
                    namespace: "DVEKGEN1.keys",
                    key: k,
                });
            }
        }

        for (i, &v) in self.w_e.iter().enumerate() {
            if !v.is_finite() {
                return Err(AbiError::NonFiniteFloat {
                    field: "w_e",
                    index: Some(i),
                });
            }
        }
        for (i, row) in self.w_t.iter().enumerate() {
            for &v in row {
                if !v.is_finite() {
                    return Err(AbiError::NonFiniteFloat {
                        field: "w_t",
                        index: Some(i),
                    });
                }
            }
        }
        for (i, &v) in self.w_u.iter().enumerate() {
            if !v.is_finite() {
                return Err(AbiError::NonFiniteFloat {
                    field: "w_u",
                    index: Some(i),
                });
            }
        }
        for (field, val) in [
            ("bias_e", self.bias_e),
            ("bias_u", self.bias_u),
            ("tau_u", self.tau_u),
            ("cal.scale", self.cal.scale),
            ("cal.shift", self.cal.shift),
            ("cal.tau_exist", self.cal.tau_exist),
            ("cal.tau_type", self.cal.tau_type),
            (
                "cal.min_feature_support_ratio",
                self.cal.min_feature_support_ratio,
            ),
            ("bc3.bias", self.bc3.bias),
            ("bc3.suppress_threshold", self.bc3.suppress_threshold),
        ] {
            if !val.is_finite() {
                return Err(AbiError::NonFiniteFloat { field, index: None });
            }
        }
        for (i, &v) in self.bias_t.iter().enumerate() {
            if !v.is_finite() {
                return Err(AbiError::NonFiniteFloat {
                    field: "bias_t",
                    index: Some(i),
                });
            }
        }
        for (i, &v) in self.cal.group_taus.iter().enumerate() {
            if !v.is_finite() {
                return Err(AbiError::NonFiniteFloat {
                    field: "cal.group_taus",
                    index: Some(i),
                });
            }
        }
        for (i, &v) in self.bc3.w_pair.iter().enumerate() {
            if !v.is_finite() {
                return Err(AbiError::NonFiniteFloat {
                    field: "bc3.w_pair",
                    index: Some(i),
                });
            }
        }
        if !(0.0..=1.0).contains(&self.cal.tau_exist) {
            return Err(AbiError::InvalidThreshold {
                field: "cal.tau_exist",
                bits: self.cal.tau_exist.to_bits(),
            });
        }
        if !(0.0..=1.0).contains(&self.tau_u) {
            return Err(AbiError::InvalidThreshold {
                field: "tau_u",
                bits: self.tau_u.to_bits(),
            });
        }
        Ok(())
    }

    pub fn to_bytes(&self) -> Vec<u8> {
        let mut buf = Vec::with_capacity(256 + self.keys.len() * 36);
        buf.extend_from_slice(DVEK_MAGIC);
        push_u32(&mut buf, self.version);
        push_u32(&mut buf, self.feature_abi_version);
        push_str(&mut buf, &self.origin_tag);
        buf.push(u8::from(self.self_reported_parity_flag));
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
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum SourceAbiFormat {
    Dv7Cap01,
    DvEkGen1,
    DvRvGen2,
}

impl SourceAbiFormat {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Dv7Cap01 => "DV7CAP01",
            Self::DvEkGen1 => "DVEKGEN1",
            Self::DvRvGen2 => "DVRVGEN2",
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum OriginPipeline {
    Dv7Composed = 1,
    Ek01K3SixChannel = 2,
    DvRv01PortableV2 = 3,
}

impl OriginPipeline {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Dv7Composed => "DV7_COMPOSED_3NS",
            Self::Ek01K3SixChannel => "DV_EK01_K3_6CH",
            Self::DvRv01PortableV2 => "DV_RV01_PORTABLE_V2",
        }
    }

    fn to_u8(self) -> u8 {
        self as u8
    }

    fn from_u8(c: u8) -> Result<Self, AbiError> {
        match c {
            1 => Ok(Self::Dv7Composed),
            2 => Ok(Self::Ek01K3SixChannel),
            3 => Ok(Self::DvRv01PortableV2),
            _ => Err(AbiError::InvalidOriginCode(c)),
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum OntologyWeightPrecision {
    F32 = 1,
    F64 = 2,
}

impl OntologyWeightPrecision {
    fn from_u8(c: u8) -> Result<Self, AbiError> {
        match c {
            1 => Ok(Self::F32),
            2 => Ok(Self::F64),
            _ => Err(AbiError::InvalidPrecisionCode(c)),
        }
    }
}

#[derive(Clone)]
pub enum BoundaryPolicySpec {
    Bc0Unfiltered,
    Bc1Unary { min_tokens: u32, q_margin: f64 },
    Bc3Pairwise(PairwiseBoundaryCompat),
}

impl fmt::Debug for BoundaryPolicySpec {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::Bc0Unfiltered => write!(f, "Bc0Unfiltered"),
            Self::Bc1Unary {
                min_tokens,
                q_margin,
            } => f
                .debug_struct("Bc1Unary")
                .field("min_tokens", min_tokens)
                .field("q_margin", q_margin)
                .finish(),
            Self::Bc3Pairwise(b) => f
                .debug_struct("Bc3Pairwise")
                .field("w_pair", &b.w_pair)
                .field("bias", &b.bias)
                .field("suppress_threshold", &b.suppress_threshold)
                .finish(),
        }
    }
}

impl PartialEq for BoundaryPolicySpec {
    fn eq(&self, other: &Self) -> bool {
        match (self, other) {
            (Self::Bc0Unfiltered, Self::Bc0Unfiltered) => true,
            (
                Self::Bc1Unary {
                    min_tokens: m1,
                    q_margin: q1,
                },
                Self::Bc1Unary {
                    min_tokens: m2,
                    q_margin: q2,
                },
            ) => m1 == m2 && q1 == q2,
            (Self::Bc3Pairwise(a), Self::Bc3Pairwise(b)) => {
                a.w_pair == b.w_pair
                    && a.bias == b.bias
                    && a.suppress_threshold == b.suppress_threshold
            }
            _ => false,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct DeferralPolicy {
    pub enabled: bool,
    pub tau_defer: f64,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct FeatureNamespaceSummary {
    pub dim_base: usize,
    pub dim_rf3: usize,
    pub dim_rf1: usize,
    pub total_keys: usize,
    pub dim_adm: usize,
    pub dim_typ: usize,
    pub dim_onto: usize,
    pub base_sha256: String,
    pub rf3_sha256: String,
    pub rf1_sha256: String,
    pub keys_sorted: bool,
}

/// Unforgeable receipt minted exclusively after an actual runtime reference check passes.
#[derive(Clone, Debug, PartialEq)]
pub struct ParityVerificationReceipt {
    pub ref_id: String,
    pub generation_sha256: String,
    pub max_q_diff: f64,
    pub max_u_diff: f64,
    pub max_r_diff: f64,
    pub decision_diffs: usize,
    pub probe_count: usize,
    _sealed: (),
}

impl ParityVerificationReceipt {
    /// Mint a parity receipt only when measured tolerances and decision parity satisfy strict bounds.
    pub fn issue_if_exact(
        ref_id: impl Into<String>,
        generation_sha256: impl Into<String>,
        max_q_diff: f64,
        max_u_diff: f64,
        max_r_diff: f64,
        decision_diffs: usize,
        probe_count: usize,
        tolerance: f64,
    ) -> Result<Self, AbiError> {
        if probe_count == 0
            || !max_q_diff.is_finite()
            || !max_u_diff.is_finite()
            || !max_r_diff.is_finite()
            || max_q_diff > tolerance
            || max_u_diff > tolerance
            || max_r_diff > tolerance
            || decision_diffs != 0
        {
            return Err(AbiError::DimensionMismatch {
                field: "parity_verification_failed",
                expected: 0,
                actual: decision_diffs.max(usize::from(probe_count == 0)),
            });
        }
        Ok(Self {
            ref_id: ref_id.into(),
            generation_sha256: generation_sha256.into(),
            max_q_diff,
            max_u_diff,
            max_r_diff,
            decision_diffs,
            probe_count,
            _sealed: (),
        })
    }
}

/// Unified versioned portable generation (`DVRVGEN2`) supporting lossless `DV7CAP01` and `DVEKGEN1` intake.
#[derive(Clone, Debug)]
pub struct PortableRendezvousGenV2 {
    pub format_version: u32,
    pub feature_abi_version: u32,
    pub source_format: SourceAbiFormat,
    pub origin_pipeline: OriginPipeline,
    pub origin_tag: String,
    /// Cryptographic SHA-256 of the source artifact bytes (or canonical DVRVGEN2 buffer).
    pub generation_sha256: String,
    /// Untrusted self-reported parity flag from source headers (never authoritative).
    pub self_reported_parity_flag: Option<bool>,
    /// Strictly runtime-populated reference parity tag; ALWAYS `None` after deserialization/intake.
    pub parity_verified_against_ref: Option<String>,
    pub cfg: HeadSpecificConfig,
    pub min_df_ext: u32,
    pub base_vocab_len: Option<u32>,
    pub lane_mask_bits: u16,
    pub ext_cfg_flags: u8,
    pub base_keys: Vec<u64>,
    pub rf3_keys: Vec<u64>,
    pub rf1_keys: Vec<u64>,
    pub keys_sorted: bool,
    pub w_e: Vec<f32>,
    pub b_e: f64,
    pub w_t: Vec<[f32; 4]>,
    pub b_t: [f64; 4],
    pub w_u: Vec<f64>,
    pub w_u_precision: OntologyWeightPrecision,
    pub b_u: f64,
    pub tau_u: f64,
    pub cal: CalibratedPolicy,
    pub boundary: BoundaryPolicySpec,
    pub deferral: DeferralPolicy,
}

impl PortableRendezvousGenV2 {
    pub fn from_dv7_capsule(cap: &Dv7CapsuleV1) -> Result<Self, AbiError> {
        cap.validate()?;
        let cal = CalibratedPolicy {
            name: "DV7_CAL_PLATT".to_string(),
            scale: cap.cal_scale,
            shift: cap.cal_shift,
            tau_exist: cap.tau_exist,
            tau_type: 0.0,
            min_feature_support_ratio: 0.0,
            group_taus: [cap.tau_exist; 4],
            group_counts: [0; 4],
        };
        let boundary = if cap.cfg.use_bc1 {
            BoundaryPolicySpec::Bc1Unary {
                min_tokens: 4,
                q_margin: 0.08,
            }
        } else {
            BoundaryPolicySpec::Bc0Unfiltered
        };
        let gen = Self {
            format_version: DVRV_FORMAT_VERSION,
            feature_abi_version: DVRV_FEATURE_ABI_VERSION,
            source_format: SourceAbiFormat::Dv7Cap01,
            origin_pipeline: OriginPipeline::Dv7Composed,
            origin_tag: "DV7_FROZEN_COMPOSED".to_string(),
            generation_sha256: cap.file_sha256_hex.clone(),
            self_reported_parity_flag: None,
            parity_verified_against_ref: None,
            cfg: cap.cfg,
            min_df_ext: cap.min_df_ext,
            base_vocab_len: None,
            lane_mask_bits: 0x00FF,
            ext_cfg_flags: 0,
            base_keys: cap.base_keys.clone(),
            rf3_keys: cap.rf3_keys.clone(),
            rf1_keys: cap.rf1_keys.clone(),
            keys_sorted: true,
            w_e: cap.w_e.clone(),
            b_e: cap.b_e as f64,
            w_t: cap.w_t.clone(),
            b_t: [
                cap.b_t[0] as f64,
                cap.b_t[1] as f64,
                cap.b_t[2] as f64,
                cap.b_t[3] as f64,
            ],
            w_u: cap.w_u.iter().map(|&v| v as f64).collect(),
            w_u_precision: OntologyWeightPrecision::F32,
            b_u: cap.b_u as f64,
            tau_u: cap.tau_u,
            cal,
            boundary,
            deferral: DeferralPolicy {
                enabled: cap.cfg.use_deferral,
                tau_defer: cap.tau_defer,
            },
        };
        gen.validate()?;
        Ok(gen)
    }

    pub fn from_ek01_gen(ek: &DvEkGen1) -> Result<Self, AbiError> {
        ek.validate()?;
        let cfg = HeadSpecificConfig {
            adm_rf3: false,
            typ_rf1: false,
            onto_rf1: false,
            use_bc1: false,
            use_u4: true,
            use_deferral: false,
        };
        let gen = Self {
            format_version: DVRV_FORMAT_VERSION,
            feature_abi_version: DVRV_FEATURE_ABI_VERSION,
            source_format: SourceAbiFormat::DvEkGen1,
            origin_pipeline: OriginPipeline::Ek01K3SixChannel,
            origin_tag: ek.origin_tag.clone(),
            generation_sha256: ek.file_sha256_hex.clone(),
            // Never trust self_reported_parity_flag as verified parity!
            self_reported_parity_flag: Some(ek.self_reported_parity_flag),
            parity_verified_against_ref: None,
            cfg,
            min_df_ext: 0,
            base_vocab_len: Some(ek.base_vocab_len),
            lane_mask_bits: ek.lane_mask_bits,
            ext_cfg_flags: ek.ext_cfg_flags,
            base_keys: ek.keys.clone(),
            rf3_keys: Vec::new(),
            rf1_keys: Vec::new(),
            keys_sorted: ek.keys.windows(2).all(|w| w[0] < w[1]),
            w_e: ek.w_e.clone(),
            b_e: ek.bias_e,
            w_t: ek.w_t.clone(),
            b_t: ek.bias_t,
            w_u: ek.w_u.clone(),
            w_u_precision: OntologyWeightPrecision::F64,
            b_u: ek.bias_u,
            tau_u: ek.tau_u,
            cal: ek.cal.clone(),
            boundary: BoundaryPolicySpec::Bc3Pairwise(ek.bc3.clone()),
            deferral: DeferralPolicy {
                enabled: false,
                tau_defer: 0.0,
            },
        };
        gen.validate()?;
        Ok(gen)
    }

    /// Marks this generation as parity-verified strictly using an unforgeable `ParityVerificationReceipt`.
    pub fn mark_parity_verified(
        &mut self,
        receipt: &ParityVerificationReceipt,
    ) -> Result<(), AbiError> {
        if receipt.generation_sha256 != self.generation_sha256 {
            return Err(AbiError::ChecksumMismatch {
                format: "ParityVerificationReceipt",
                expected: self.generation_sha256.clone(),
                actual: receipt.generation_sha256.clone(),
            });
        }
        self.parity_verified_against_ref = Some(receipt.ref_id.clone());
        Ok(())
    }

    pub fn namespace_summary(&self) -> FeatureNamespaceSummary {
        let dim_base = self.base_keys.len();
        let dim_rf3 = self.rf3_keys.len();
        let dim_rf1 = self.rf1_keys.len();
        FeatureNamespaceSummary {
            dim_base,
            dim_rf3,
            dim_rf1,
            total_keys: dim_base + dim_rf3 + dim_rf1,
            dim_adm: self.w_e.len(),
            dim_typ: self.w_t.len(),
            dim_onto: self.w_u.len(),
            base_sha256: hash_u64_le(&self.base_keys),
            rf3_sha256: hash_u64_le(&self.rf3_keys),
            rf1_sha256: hash_u64_le(&self.rf1_keys),
            keys_sorted: self.keys_sorted,
        }
    }

    pub fn validate(&self) -> Result<(), AbiError> {
        if self.base_keys.is_empty() {
            return Err(AbiError::EmptyBaseUniverse);
        }
        let dim_base = self.base_keys.len();
        let expected_adm = dim_base + if self.cfg.adm_rf3 { self.rf3_keys.len() } else { 0 };
        let expected_typ = dim_base + if self.cfg.typ_rf1 { self.rf1_keys.len() } else { 0 };
        let expected_onto = dim_base + if self.cfg.onto_rf1 { self.rf1_keys.len() } else { 0 };

        if self.w_e.len() != expected_adm {
            return Err(AbiError::DimensionMismatch {
                field: "w_e",
                expected: expected_adm,
                actual: self.w_e.len(),
            });
        }
        if self.w_t.len() != expected_typ {
            return Err(AbiError::DimensionMismatch {
                field: "w_t",
                expected: expected_typ,
                actual: self.w_t.len(),
            });
        }
        if self.w_u.len() != expected_onto {
            return Err(AbiError::DimensionMismatch {
                field: "w_u",
                expected: expected_onto,
                actual: self.w_u.len(),
            });
        }

        if self.keys_sorted {
            check_strictly_sorted("U_base", &self.base_keys)?;
            check_strictly_sorted("L_RF3", &self.rf3_keys)?;
            check_strictly_sorted("L_RF1", &self.rf1_keys)?;
            check_sorted_disjoint("U_base", &self.base_keys, "L_RF3", &self.rf3_keys)?;
            check_sorted_disjoint("U_base", &self.base_keys, "L_RF1", &self.rf1_keys)?;
            check_sorted_disjoint("L_RF3", &self.rf3_keys, "L_RF1", &self.rf1_keys)?;
        } else {
            let mut base_set = BTreeSet::new();
            for &k in &self.base_keys {
                if !base_set.insert(k) {
                    return Err(AbiError::DuplicateKey {
                        namespace: "U_base",
                        key: k,
                    });
                }
            }
            if !self.rf3_keys.is_empty() || !self.rf1_keys.is_empty() {
                check_strictly_sorted("L_RF3", &self.rf3_keys)?;
                check_strictly_sorted("L_RF1", &self.rf1_keys)?;
                check_sorted_disjoint("L_RF3", &self.rf3_keys, "L_RF1", &self.rf1_keys)?;
                for &k in &self.rf3_keys {
                    if base_set.contains(&k) {
                        return Err(AbiError::OverlappingNamespaces {
                            left: "U_base",
                            right: "L_RF3",
                            overlap_count: 1,
                        });
                    }
                }
                for &k in &self.rf1_keys {
                    if base_set.contains(&k) {
                        return Err(AbiError::OverlappingNamespaces {
                            left: "U_base",
                            right: "L_RF1",
                            overlap_count: 1,
                        });
                    }
                }
            }
        }

        for (i, &v) in self.w_e.iter().enumerate() {
            if !v.is_finite() {
                return Err(AbiError::NonFiniteFloat {
                    field: "w_e",
                    index: Some(i),
                });
            }
        }
        for (i, row) in self.w_t.iter().enumerate() {
            for &v in row {
                if !v.is_finite() {
                    return Err(AbiError::NonFiniteFloat {
                        field: "w_t",
                        index: Some(i),
                    });
                }
            }
        }
        for (i, &v) in self.w_u.iter().enumerate() {
            if !v.is_finite() {
                return Err(AbiError::NonFiniteFloat {
                    field: "w_u",
                    index: Some(i),
                });
            }
        }
        for (field, val) in [
            ("b_e", self.b_e),
            ("b_u", self.b_u),
            ("tau_u", self.tau_u),
            ("cal.scale", self.cal.scale),
            ("cal.shift", self.cal.shift),
            ("cal.tau_exist", self.cal.tau_exist),
            ("deferral.tau_defer", self.deferral.tau_defer),
        ] {
            if !val.is_finite() {
                return Err(AbiError::NonFiniteFloat { field, index: None });
            }
        }
        for (i, &v) in self.b_t.iter().enumerate() {
            if !v.is_finite() {
                return Err(AbiError::NonFiniteFloat {
                    field: "b_t",
                    index: Some(i),
                });
            }
        }
        if !(0.0..=1.0).contains(&self.cal.tau_exist) {
            return Err(AbiError::InvalidThreshold {
                field: "cal.tau_exist",
                bits: self.cal.tau_exist.to_bits(),
            });
        }
        if !(0.0..=1.0).contains(&self.tau_u) {
            return Err(AbiError::InvalidThreshold {
                field: "tau_u",
                bits: self.tau_u.to_bits(),
            });
        }
        if !(0.0..=1.0).contains(&self.deferral.tau_defer) {
            return Err(AbiError::InvalidThreshold {
                field: "deferral.tau_defer",
                bits: self.deferral.tau_defer.to_bits(),
            });
        }
        Ok(())
    }

    /// Encode to versioned `DVRVGEN2` binary capsule with raw 32-byte FIPS 180-4 SHA-256 trailer.
    /// Does NOT encode any trusted verification flag — loaded instances always start with `parity_verified_against_ref = None`.
    pub fn to_dvrvgen2_bytes(&self) -> Vec<u8> {
        let mut buf = Vec::with_capacity(512 + self.base_keys.len() * 40);
        buf.extend_from_slice(DVRV_MAGIC);
        push_u32(&mut buf, DVRV_FORMAT_VERSION);
        push_u32(&mut buf, DVRV_FEATURE_ABI_VERSION);
        buf.push(self.origin_pipeline.to_u8());
        push_str(&mut buf, &self.origin_tag);
        push_str(&mut buf, &self.generation_sha256);

        let flags: u32 = (self.cfg.adm_rf3 as u32)
            | ((self.cfg.typ_rf1 as u32) << 1)
            | ((self.cfg.onto_rf1 as u32) << 2)
            | ((self.cfg.use_bc1 as u32) << 3)
            | ((self.cfg.use_u4 as u32) << 4)
            | ((self.cfg.use_deferral as u32) << 5)
            | ((self.keys_sorted as u32) << 6);
        push_u32(&mut buf, flags);
        push_u32(&mut buf, self.min_df_ext);
        push_u32(&mut buf, self.base_vocab_len.unwrap_or(u32::MAX));
        buf.extend_from_slice(&self.lane_mask_bits.to_le_bytes());
        buf.push(self.ext_cfg_flags);
        buf.push(self.w_u_precision as u8);

        push_u32(&mut buf, self.base_keys.len() as u32);
        push_u32(&mut buf, self.rf3_keys.len() as u32);
        push_u32(&mut buf, self.rf1_keys.len() as u32);
        push_u32(&mut buf, self.w_e.len() as u32);
        push_u32(&mut buf, self.w_t.len() as u32);
        push_u32(&mut buf, self.w_u.len() as u32);

        for &k in &self.base_keys {
            push_u64(&mut buf, k);
        }
        for &k in &self.rf3_keys {
            push_u64(&mut buf, k);
        }
        for &k in &self.rf1_keys {
            push_u64(&mut buf, k);
        }
        for &w in &self.w_e {
            push_f32(&mut buf, w);
        }
        push_f64(&mut buf, self.b_e);
        for row in &self.w_t {
            for &c in row {
                push_f32(&mut buf, c);
            }
        }
        for &c in &self.b_t {
            push_f64(&mut buf, c);
        }
        match self.w_u_precision {
            OntologyWeightPrecision::F32 => {
                for &w in &self.w_u {
                    push_f32(&mut buf, w as f32);
                }
            }
            OntologyWeightPrecision::F64 => {
                for &w in &self.w_u {
                    push_f64(&mut buf, w);
                }
            }
        }
        push_f64(&mut buf, self.b_u);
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

        match &self.boundary {
            BoundaryPolicySpec::Bc0Unfiltered => buf.push(0),
            BoundaryPolicySpec::Bc1Unary {
                min_tokens,
                q_margin,
            } => {
                buf.push(1);
                push_u32(&mut buf, *min_tokens);
                push_f64(&mut buf, *q_margin);
            }
            BoundaryPolicySpec::Bc3Pairwise(bc3) => {
                buf.push(3);
                for &w in &bc3.w_pair {
                    push_f64(&mut buf, w);
                }
                push_f64(&mut buf, bc3.bias);
                push_f64(&mut buf, bc3.suppress_threshold);
            }
        }

        buf.push(u8::from(self.deferral.enabled));
        push_f64(&mut buf, self.deferral.tau_defer);

        let digest = sha256::digest(&buf);
        buf.extend_from_slice(&digest);
        buf
    }

    pub fn from_dvrvgen2_bytes(bytes: &[u8]) -> Result<Self, AbiError> {
        const MIN_LEN: usize = 8 + 32;
        if bytes.len() < MIN_LEN {
            return Err(AbiError::BufferTooShort {
                format: "DVRVGEN2",
                expected_min: MIN_LEN,
                actual: bytes.len(),
            });
        }
        let mut magic = [0u8; 8];
        magic.copy_from_slice(&bytes[..8]);
        if &magic != DVRV_MAGIC {
            return Err(AbiError::InvalidMagic {
                expected: "DVRVGEN2".to_string(),
                actual: magic,
            });
        }
        let body_len = bytes.len() - 32;
        let body = &bytes[..body_len];
        let actual_sha = sha256::digest(body);
        if actual_sha.as_slice() != &bytes[body_len..] {
            let mut exp = [0u8; 32];
            exp.copy_from_slice(&bytes[body_len..]);
            return Err(AbiError::ChecksumMismatch {
                format: "DVRVGEN2",
                expected: sha256::hex(&exp),
                actual: sha256::hex(&actual_sha),
            });
        }

        let mut c = Cursor::new(body, 8);
        let format_version = c.read_u32("format_version")?;
        if format_version != DVRV_FORMAT_VERSION {
            return Err(AbiError::UnsupportedVersion {
                format: "DVRVGEN2",
                version: format_version,
            });
        }
        let feature_abi_version = c.read_u32("feature_abi_version")?;
        if feature_abi_version != DVRV_FEATURE_ABI_VERSION {
            return Err(AbiError::UnsupportedFeatureAbi {
                format: "DVRVGEN2",
                version: feature_abi_version,
            });
        }
        let origin_pipeline = OriginPipeline::from_u8(c.read_u8("origin_pipeline")?)?;
        let origin_tag = c.read_string("origin_tag")?;
        let source_sha_str = c.read_string("source_sha256")?;
        let generation_sha256 = if source_sha_str.len() == 64 {
            source_sha_str
        } else {
            sha256::digest_hex(bytes)
        };

        let flags = c.read_u32("flags")?;
        let cfg = HeadSpecificConfig {
            adm_rf3: (flags & 1) != 0,
            typ_rf1: (flags & 2) != 0,
            onto_rf1: (flags & 4) != 0,
            use_bc1: (flags & 8) != 0,
            use_u4: (flags & 16) != 0,
            use_deferral: (flags & 32) != 0,
        };
        let keys_sorted = (flags & 64) != 0;
        let min_df_ext = c.read_u32("min_df_ext")?;
        let bvl = c.read_u32("base_vocab_len")?;
        let base_vocab_len = if bvl == u32::MAX { None } else { Some(bvl) };
        let lane_mask_bits = c.read_u16("lane_mask_bits")?;
        let ext_cfg_flags = c.read_u8("ext_cfg_flags")?;
        let w_u_precision = OntologyWeightPrecision::from_u8(c.read_u8("w_u_precision")?)?;

        let n_base = c.read_u32("n_base")? as usize;
        let n_rf3 = c.read_u32("n_rf3")? as usize;
        let n_rf1 = c.read_u32("n_rf1")? as usize;
        let n_we = c.read_u32("n_we")? as usize;
        let n_wt = c.read_u32("n_wt")? as usize;
        let n_wu = c.read_u32("n_wu")? as usize;

        let wu_elem_size = match w_u_precision {
            OntologyWeightPrecision::F32 => 4usize,
            OntologyWeightPrecision::F64 => 8usize,
        };
        let min_arrays = (n_base + n_rf3 + n_rf1)
            .checked_mul(8)
            .and_then(|s| s.checked_add(n_we.checked_mul(4)?))
            .and_then(|s| s.checked_add(n_wt.checked_mul(16)?))
            .and_then(|s| s.checked_add(n_wu.checked_mul(wu_elem_size)?))
            .ok_or(AbiError::PayloadLengthMismatch {
                format: "DVRVGEN2",
                expected: usize::MAX,
                actual: body_len,
            })?;
        if c.remaining() < min_arrays {
            return Err(AbiError::UnexpectedEof {
                field: "weight_and_key_tables",
                offset: c.pos,
                needed: min_arrays,
                available: c.remaining(),
            });
        }

        let mut base_keys = Vec::with_capacity(n_base);
        for _ in 0..n_base {
            base_keys.push(c.read_u64("base_keys")?);
        }
        let mut rf3_keys = Vec::with_capacity(n_rf3);
        for _ in 0..n_rf3 {
            rf3_keys.push(c.read_u64("rf3_keys")?);
        }
        let mut rf1_keys = Vec::with_capacity(n_rf1);
        for _ in 0..n_rf1 {
            rf1_keys.push(c.read_u64("rf1_keys")?);
        }
        let mut w_e = Vec::with_capacity(n_we);
        for _ in 0..n_we {
            w_e.push(c.read_f32("w_e")?);
        }
        let b_e = c.read_f64("b_e")?;
        let mut w_t = Vec::with_capacity(n_wt);
        for _ in 0..n_wt {
            w_t.push([
                c.read_f32("w_t")?,
                c.read_f32("w_t")?,
                c.read_f32("w_t")?,
                c.read_f32("w_t")?,
            ]);
        }
        let b_t = [
            c.read_f64("b_t")?,
            c.read_f64("b_t")?,
            c.read_f64("b_t")?,
            c.read_f64("b_t")?,
        ];
        let mut w_u = Vec::with_capacity(n_wu);
        match w_u_precision {
            OntologyWeightPrecision::F32 => {
                for _ in 0..n_wu {
                    w_u.push(c.read_f32("w_u")? as f64);
                }
            }
            OntologyWeightPrecision::F64 => {
                for _ in 0..n_wu {
                    w_u.push(c.read_f64("w_u")?);
                }
            }
        }
        let b_u = c.read_f64("b_u")?;
        let tau_u = c.read_f64("tau_u")?;

        let cal_name = c.read_string("cal.name")?;
        let scale = c.read_f64("cal.scale")?;
        let shift = c.read_f64("cal.shift")?;
        let tau_exist = c.read_f64("cal.tau_exist")?;
        let tau_type = c.read_f64("cal.tau_type")?;
        let min_feature_support_ratio = c.read_f64("cal.min_feature_support_ratio")?;
        let mut group_taus = [0.5; 4];
        let mut group_counts = [0usize; 4];
        for j in 0..4 {
            group_taus[j] = c.read_f64("cal.group_taus")?;
            group_counts[j] = c.read_u64("cal.group_counts")? as usize;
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

        let boundary = match c.read_u8("boundary_code")? {
            0 => BoundaryPolicySpec::Bc0Unfiltered,
            1 => BoundaryPolicySpec::Bc1Unary {
                min_tokens: c.read_u32("bc1.min_tokens")?,
                q_margin: c.read_f64("bc1.q_margin")?,
            },
            3 => {
                let mut w_pair = [0.0; 7];
                for wp in &mut w_pair {
                    *wp = c.read_f64("bc3.w_pair")?;
                }
                let bias = c.read_f64("bc3.bias")?;
                let suppress_threshold = c.read_f64("bc3.suppress_threshold")?;
                BoundaryPolicySpec::Bc3Pairwise(PairwiseBoundaryCompat {
                    w_pair,
                    bias,
                    suppress_threshold,
                })
            }
            other => return Err(AbiError::InvalidBoundaryCode(other)),
        };

        let def_enabled = c.read_u8("deferral.enabled")? != 0;
        let tau_defer = c.read_f64("deferral.tau_defer")?;

        if c.pos != body_len {
            return Err(AbiError::TrailingBytes {
                format: "DVRVGEN2",
                expected_end: c.pos,
                actual_end: body_len,
            });
        }

        let gen = Self {
            format_version,
            feature_abi_version,
            source_format: SourceAbiFormat::DvRvGen2,
            origin_pipeline,
            origin_tag,
            generation_sha256,
            self_reported_parity_flag: None,
            // Anti-spoofing: deserialized DVRVGEN2 always enters unverified until runtime REF check runs.
            parity_verified_against_ref: None,
            cfg,
            min_df_ext,
            base_vocab_len,
            lane_mask_bits,
            ext_cfg_flags,
            base_keys,
            rf3_keys,
            rf1_keys,
            keys_sorted,
            w_e,
            b_e,
            w_t,
            b_t,
            w_u,
            w_u_precision,
            b_u,
            tau_u,
            cal,
            boundary,
            deferral: DeferralPolicy {
                enabled: def_enabled,
                tau_defer,
            },
        };
        gen.validate()?;
        Ok(gen)
    }

    /// Reconstruct `(HeadSpecificUniverse, ComposedCapsule)` when the generation is compatible with DV7 semantics.
    pub fn to_dv7_universe_and_capsule(&self) -> (HeadSpecificUniverse, ComposedCapsule) {
        let univ = HeadSpecificUniverse::from_raw_key_vecs(
            self.base_keys.clone(),
            self.rf3_keys.clone(),
            self.rf1_keys.clone(),
            self.min_df_ext as usize,
        );
        let cap = ComposedCapsule {
            name: self.origin_tag.clone(),
            cfg: self.cfg,
            dim_base: univ.dim_base,
            dim_adm: self.w_e.len(),
            dim_typ: self.w_t.len(),
            dim_onto: self.w_u.len(),
            w_e: self.w_e.clone(),
            b_e: self.b_e as f32,
            w_t: self.w_t.clone(),
            b_t: [
                self.b_t[0] as f32,
                self.b_t[1] as f32,
                self.b_t[2] as f32,
                self.b_t[3] as f32,
            ],
            w_u: self.w_u.iter().map(|&v| v as f32).collect(),
            b_u: self.b_u as f32,
            cal_scale: self.cal.scale,
            cal_shift: self.cal.shift,
            tau_exist: self.cal.tau_exist,
            tau_u: self.tau_u,
            tau_defer: self.deferral.tau_defer,
        };
        (univ, cap)
    }
}

struct Cursor<'a> {
    buf: &'a [u8],
    pos: usize,
}

impl<'a> Cursor<'a> {
    fn new(buf: &'a [u8], pos: usize) -> Self {
        Self { buf, pos }
    }

    fn remaining(&self) -> usize {
        self.buf.len().saturating_sub(self.pos)
    }

    fn take(&mut self, field: &'static str, n: usize) -> Result<&'a [u8], AbiError> {
        let end = self.pos.checked_add(n).ok_or(AbiError::UnexpectedEof {
            field,
            offset: self.pos,
            needed: n,
            available: self.remaining(),
        })?;
        let sl = self.buf.get(self.pos..end).ok_or(AbiError::UnexpectedEof {
            field,
            offset: self.pos,
            needed: n,
            available: self.remaining(),
        })?;
        self.pos = end;
        Ok(sl)
    }

    fn read_u8(&mut self, field: &'static str) -> Result<u8, AbiError> {
        Ok(self.take(field, 1)?[0])
    }

    fn read_u16(&mut self, field: &'static str) -> Result<u16, AbiError> {
        let s = self.take(field, 2)?;
        Ok(u16::from_le_bytes([s[0], s[1]]))
    }

    fn read_u32(&mut self, field: &'static str) -> Result<u32, AbiError> {
        let s = self.take(field, 4)?;
        Ok(u32::from_le_bytes([s[0], s[1], s[2], s[3]]))
    }

    fn read_u64(&mut self, field: &'static str) -> Result<u64, AbiError> {
        let s = self.take(field, 8)?;
        Ok(u64::from_le_bytes([
            s[0], s[1], s[2], s[3], s[4], s[5], s[6], s[7],
        ]))
    }

    fn read_f32(&mut self, field: &'static str) -> Result<f32, AbiError> {
        let s = self.take(field, 4)?;
        Ok(f32::from_le_bytes([s[0], s[1], s[2], s[3]]))
    }

    fn read_f64(&mut self, field: &'static str) -> Result<f64, AbiError> {
        let s = self.take(field, 8)?;
        Ok(f64::from_le_bytes([
            s[0], s[1], s[2], s[3], s[4], s[5], s[6], s[7],
        ]))
    }

    fn read_string(&mut self, field: &'static str) -> Result<String, AbiError> {
        let len = self.read_u32(field)? as usize;
        let sl = self.take(field, len)?;
        String::from_utf8(sl.to_vec()).map_err(|_| AbiError::InvalidUtf8 { field })
    }
}

fn push_u32(b: &mut Vec<u8>, v: u32) {
    b.extend_from_slice(&v.to_le_bytes());
}

fn push_u64(b: &mut Vec<u8>, v: u64) {
    b.extend_from_slice(&v.to_le_bytes());
}

fn push_f32(b: &mut Vec<u8>, v: f32) {
    b.extend_from_slice(&v.to_le_bytes());
}

fn push_f64(b: &mut Vec<u8>, v: f64) {
    b.extend_from_slice(&v.to_le_bytes());
}

fn push_str(b: &mut Vec<u8>, s: &str) {
    push_u32(b, s.len() as u32);
    b.extend_from_slice(s.as_bytes());
}

fn hash_u64_le(keys: &[u64]) -> String {
    let mut bytes = Vec::with_capacity(keys.len() * 8);
    for &k in keys {
        bytes.extend_from_slice(&k.to_le_bytes());
    }
    sha256::digest_hex(&bytes)
}

fn check_strictly_sorted(namespace: &'static str, keys: &[u64]) -> Result<(), AbiError> {
    for i in 1..keys.len() {
        if keys[i] <= keys[i - 1] {
            return Err(AbiError::UnsortedOrDuplicateKey {
                namespace,
                index: i,
                prev_key: keys[i - 1],
                key: keys[i],
            });
        }
    }
    Ok(())
}

fn check_sorted_disjoint(
    left_ns: &'static str,
    left: &[u64],
    right_ns: &'static str,
    right: &[u64],
) -> Result<(), AbiError> {
    let (mut i, mut j, mut overlap) = (0usize, 0usize, 0usize);
    while i < left.len() && j < right.len() {
        if left[i] < right[j] {
            i += 1;
        } else if right[j] < left[i] {
            j += 1;
        } else {
            overlap += 1;
            i += 1;
            j += 1;
        }
    }
    if overlap > 0 {
        return Err(AbiError::OverlappingNamespaces {
            left: left_ns,
            right: right_ns,
            overlap_count: overlap,
        });
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{DV7_FROZEN_CAP_PATH, EK01_FROZEN_BIN_PATH};

    #[test]
    fn decode_dv7_frozen_capsule_and_reconcile_600b_diff() {
        let bytes = std::fs::read(DV7_FROZEN_CAP_PATH).expect("read frozen DV7CAP01");
        assert_eq!(bytes.len(), DV7_FROZEN_ACTUAL_BYTES);
        let cap = Dv7CapsuleV1::from_bytes(&bytes).expect("decode DV7CAP01");

        assert_eq!(
            cap.file_sha256_hex,
            "4c5ae2d2d9e1cd5f6ad3945892b9097e812480f0ec79912a02b9cd832cced61a"
        );
        assert_eq!(cap.base_keys.len(), DV7_EXPECTED_BASE_DIM);
        assert_eq!(cap.rf3_keys.len(), DV7_EXPECTED_RF3_DIM);
        assert_eq!(cap.rf1_keys.len(), DV7_EXPECTED_RF1_DIM);
        assert_eq!(
            cap.base_keys.len() + cap.rf3_keys.len() + cap.rf1_keys.len(),
            DV7_EXPECTED_TOTAL_KEYS
        );
        assert_eq!(cap.w_e.len(), 25_808);
        assert_eq!(cap.w_t.len(), 24_658);
        assert_eq!(cap.w_u.len(), 24_658);
        assert!(cap.cfg.adm_rf3 && cap.cfg.typ_rf1 && cap.cfg.onto_rf1);
        assert!(cap.cfg.use_bc1 && cap.cfg.use_u4 && cap.cfg.use_deferral);
        assert!((cap.tau_exist - 0.24).abs() < 1e-12);
        assert!((cap.tau_u - 0.50).abs() < 1e-12);
        assert!((cap.tau_defer - 0.40).abs() < 1e-12);

        let (b_sha, r3_sha, r1_sha) = cap.namespace_sha256_hex();
        assert_eq!(
            b_sha,
            "28e9a7987f43f4a8e0011f68bdac2a18879b54bea39f39e0e67a98749cb50029"
        );
        assert_eq!(
            r3_sha,
            "5e62212131e3780f9e36f9629fb4dd1f25eed019320ecc63cfcf5644d448dea7"
        );
        assert_eq!(
            r1_sha,
            "3335a2ad6fbb36f090a809e9d729aef06ff65e8ec2a95e30f1232031b49051a1"
        );

        let bd = cap.capsule_byte_breakdown();
        assert_eq!(bd.actual_total_bytes, 877_512);
        assert_eq!(bd.ledger_reported_bytes, 878_112);
        assert_eq!(bd.total_ledger_delta, -600);
        assert_eq!(bd.ledger_w_u_delta, -8);
        assert_eq!(bd.ledger_boundary_cal_delta, -152);
        assert_eq!(bd.ledger_provenance_delta, -440);
        assert!(bd.is_exact_reconciled());

        // Byte-for-byte lossless re-serialization.
        assert_eq!(cap.to_bytes(), bytes);
    }

    #[test]
    fn decode_ek01_frozen_bin_and_dvrvgen2_roundtrip() {
        let ek_bytes = std::fs::read(EK01_FROZEN_BIN_PATH).expect("read frozen DVEKGEN1");
        assert_eq!(ek_bytes.len(), 552_717);
        let ek = DvEkGen1::from_bytes(&ek_bytes).expect("decode DVEKGEN1");
        assert_eq!(
            ek.file_sha256_hex,
            "875f8916534eafac027e06913b4e0ab815d993f0b8fbd97190c40234f99d6277"
        );
        assert_eq!(ek.origin_tag, "DV-00A.3b-R/AG3_1:4_6CH");
        assert_eq!(ek.keys.len(), 15_343);
        assert!(ek.self_reported_parity_flag);
        assert_eq!(ek.to_bytes(), ek_bytes);

        let v2_ek = PortableRendezvousGenV2::from_ek01_gen(&ek).expect("adapt DVEKGEN1");
        assert!(
            v2_ek.parity_verified_against_ref.is_none(),
            "self-reported parity flag must NEVER set parity_verified_against_ref"
        );
        let v2_ek_bytes = v2_ek.to_dvrvgen2_bytes();
        let v2_ek_back =
            PortableRendezvousGenV2::from_dvrvgen2_bytes(&v2_ek_bytes).expect("decode DVRVGEN2");
        assert_eq!(v2_ek_back.w_u, v2_ek.w_u);
        assert_eq!(v2_ek_back.base_keys, v2_ek.base_keys);
        assert_eq!(v2_ek_back.boundary, v2_ek.boundary);
        assert!(v2_ek_back.parity_verified_against_ref.is_none());

        let dv7 = Dv7CapsuleV1::from_file(Path::new(DV7_FROZEN_CAP_PATH)).unwrap();
        let v2_dv7 = PortableRendezvousGenV2::from_dv7_capsule(&dv7).expect("adapt DV7CAP01");
        let v2_dv7_bytes = v2_dv7.to_dvrvgen2_bytes();
        let v2_dv7_back = PortableRendezvousGenV2::from_dvrvgen2_bytes(&v2_dv7_bytes).unwrap();
        assert_eq!(v2_dv7_back.base_keys, v2_dv7.base_keys);
        assert_eq!(v2_dv7_back.rf3_keys, v2_dv7.rf3_keys);
        assert_eq!(v2_dv7_back.rf1_keys, v2_dv7.rf1_keys);
        assert_eq!(v2_dv7_back.w_e, v2_dv7.w_e);
        assert_eq!(v2_dv7_back.w_t, v2_dv7.w_t);
        assert_eq!(v2_dv7_back.w_u, v2_dv7.w_u);
        assert!(v2_dv7_back.parity_verified_against_ref.is_none());
    }
}
