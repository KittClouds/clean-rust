//! Physical byte accounting (`AssociativeMemoryLedger`), quantized payload representation,
//! and downstream `AM-G` equal-budget matching helpers.

use crate::json::Json;

/// Physical storage encoding for the associative matrix payload.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum PayloadEncoding {
    /// Exact IEEE-754 `f64` matrix (`8` bytes per entry).
    F64,
    /// Single-precision `f32` matrix (`4` bytes per entry).
    F32,
    /// Symmetric `i16` quantized matrix (`2` bytes per entry + `8` byte `f64` scale).
    QuantizedI16,
    /// Symmetric `i8` quantized matrix (`1` byte per entry + `8` byte `f64` scale).
    QuantizedI8,
}

impl PayloadEncoding {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::F64 => "F64",
            Self::F32 => "F32",
            Self::QuantizedI16 => "QUANTIZED_I16",
            Self::QuantizedI8 => "QUANTIZED_I8",
        }
    }

    /// Exact physical bytes required for a `d_val x d_key` matrix under this encoding.
    pub fn matrix_bytes(self, d_val: usize, d_key: usize) -> usize {
        let n = d_val.saturating_mul(d_key);
        match self {
            Self::F64 => n.saturating_mul(8),
            Self::F32 => n.saturating_mul(4),
            Self::QuantizedI16 => n.saturating_mul(2).saturating_add(8),
            Self::QuantizedI8 => n.saturating_add(8),
        }
    }
}

/// Complete physical byte accounting ledger for associative memory comparators.
///
/// Explicitly separates all physical memory consumers so downstream `AM-G`
/// equal-budget matching cannot hide encoders, dictionaries, or scratch buffers.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct AssociativeMemoryLedger {
    pub label: String,
    pub d_key: usize,
    pub d_val: usize,
    pub payload_encoding: PayloadEncoding,
    pub matrix_payload_bytes: usize,
    pub key_value_buffer_bytes: usize,
    pub projection_encoder_table_bytes: usize,
    pub auxiliary_lookup_dict_bytes: usize,
    pub scratch_state_bytes: usize,
    pub provenance_metadata_bytes: usize,
}

impl AssociativeMemoryLedger {
    #[allow(clippy::too_many_arguments)]
    pub fn new(
        label: impl Into<String>,
        d_key: usize,
        d_val: usize,
        payload_encoding: PayloadEncoding,
        key_value_buffer_bytes: usize,
        projection_encoder_table_bytes: usize,
        auxiliary_lookup_dict_bytes: usize,
        scratch_state_bytes: usize,
        provenance_metadata_bytes: usize,
    ) -> Self {
        let matrix_payload_bytes = payload_encoding.matrix_bytes(d_val, d_key);
        Self {
            label: label.into(),
            d_key,
            d_val,
            payload_encoding,
            matrix_payload_bytes,
            key_value_buffer_bytes,
            projection_encoder_table_bytes,
            auxiliary_lookup_dict_bytes,
            scratch_state_bytes,
            provenance_metadata_bytes,
        }
    }

    /// Exact sum of all 6 physical byte categories.
    pub fn total_bytes(&self) -> usize {
        self.matrix_payload_bytes
            + self.key_value_buffer_bytes
            + self.projection_encoder_table_bytes
            + self.auxiliary_lookup_dict_bytes
            + self.scratch_state_bytes
            + self.provenance_metadata_bytes
    }

    /// Verifies that `matrix_payload_bytes` matches `(d_val, d_key, payload_encoding)`
    /// and checked summation does not overflow.
    pub fn verify_accounting(&self) -> bool {
        let expected_matrix = self.payload_encoding.matrix_bytes(self.d_val, self.d_key);
        if self.matrix_payload_bytes != expected_matrix {
            return false;
        }
        self.matrix_payload_bytes
            .checked_add(self.key_value_buffer_bytes)
            .and_then(|s| s.checked_add(self.projection_encoder_table_bytes))
            .and_then(|s| s.checked_add(self.auxiliary_lookup_dict_bytes))
            .and_then(|s| s.checked_add(self.scratch_state_bytes))
            .and_then(|s| s.checked_add(self.provenance_metadata_bytes))
            .is_some()
    }

    pub fn to_json(&self) -> Json {
        Json::obj()
            .put("label", self.label.as_str())
            .put("d_key", self.d_key)
            .put("d_val", self.d_val)
            .put("payload_encoding", self.payload_encoding.as_str())
            .put("matrix_payload_bytes", self.matrix_payload_bytes)
            .put("key_value_buffer_bytes", self.key_value_buffer_bytes)
            .put(
                "projection_encoder_table_bytes",
                self.projection_encoder_table_bytes,
            )
            .put(
                "auxiliary_lookup_dict_bytes",
                self.auxiliary_lookup_dict_bytes,
            )
            .put("scratch_state_bytes", self.scratch_state_bytes)
            .put("provenance_metadata_bytes", self.provenance_metadata_bytes)
            .put("total_bytes", self.total_bytes())
    }
}

/// Quantized physical matrix payload (`i8` or `i16` symmetric, `f32`, or `f64`).
#[derive(Clone, Debug, PartialEq)]
pub enum QuantizedPayloadData {
    F64(Vec<f64>),
    F32(Vec<f32>),
    I16 { scale: f64, data: Vec<i16> },
    I8 { scale: f64, data: Vec<i8> },
}

/// Deterministic quantized snapshot of an associative matrix `S` with exact byte size
/// and round-trip error metrics.
#[derive(Clone, Debug, PartialEq)]
pub struct QuantizedMatrixPayload {
    pub d_val: usize,
    pub d_key: usize,
    pub encoding: PayloadEncoding,
    pub payload: QuantizedPayloadData,
}

impl QuantizedMatrixPayload {
    pub fn from_f64_matrix(
        matrix: &[f64],
        d_val: usize,
        d_key: usize,
        encoding: PayloadEncoding,
    ) -> Result<Self, String> {
        if matrix.len() != d_val.saturating_mul(d_key) {
            return Err(format!(
                "matrix length {} != d_val * d_key ({} * {})",
                matrix.len(),
                d_val,
                d_key
            ));
        }
        for (idx, &v) in matrix.iter().enumerate() {
            if !v.is_finite() {
                return Err(format!("non-finite entry at index {idx} during quantization"));
            }
        }
        let payload = match encoding {
            PayloadEncoding::F64 => QuantizedPayloadData::F64(matrix.to_vec()),
            PayloadEncoding::F32 => {
                QuantizedPayloadData::F32(matrix.iter().map(|&v| v as f32).collect())
            }
            PayloadEncoding::QuantizedI16 => {
                let max_abs = matrix.iter().fold(0.0f64, |acc, &v| acc.max(v.abs()));
                let scale = if max_abs == 0.0 {
                    1.0
                } else {
                    max_abs / (i16::MAX as f64)
                };
                let data = matrix
                    .iter()
                    .map(|&v| (v / scale).round().clamp(-32767.0, 32767.0) as i16)
                    .collect();
                QuantizedPayloadData::I16 { scale, data }
            }
            PayloadEncoding::QuantizedI8 => {
                let max_abs = matrix.iter().fold(0.0f64, |acc, &v| acc.max(v.abs()));
                let scale = if max_abs == 0.0 {
                    1.0
                } else {
                    max_abs / (i8::MAX as f64)
                };
                let data = matrix
                    .iter()
                    .map(|&v| (v / scale).round().clamp(-127.0, 127.0) as i8)
                    .collect();
                QuantizedPayloadData::I8 { scale, data }
            }
        };
        Ok(Self {
            d_val,
            d_key,
            encoding,
            payload,
        })
    }

    pub fn dequantize_to_f64(&self) -> Vec<f64> {
        match &self.payload {
            QuantizedPayloadData::F64(v) => v.clone(),
            QuantizedPayloadData::F32(v) => v.iter().map(|&x| x as f64).collect(),
            QuantizedPayloadData::I16 { scale, data } => {
                data.iter().map(|&q| (q as f64) * (*scale)).collect()
            }
            QuantizedPayloadData::I8 { scale, data } => {
                data.iter().map(|&q| (q as f64) * (*scale)).collect()
            }
        }
    }

    pub fn physical_bytes(&self) -> usize {
        self.encoding.matrix_bytes(self.d_val, self.d_key)
    }

    pub fn reconstruction_errors(&self, reference: &[f64]) -> (f64, f64) {
        let recon = self.dequantize_to_f64();
        let mut max_abs = 0.0f64;
        let mut sq_sum = 0.0f64;
        for (&r, &a) in recon.iter().zip(reference.iter()) {
            let d = (r - a).abs();
            if d > max_abs {
                max_abs = d;
            }
            sq_sum += d * d;
        }
        (max_abs, sq_sum.sqrt())
    }
}

/// Helper for downstream `AM-G` equal-byte-budget matching.
pub struct AmGPhysicalBudgetHelper;

impl AmGPhysicalBudgetHelper {
    /// Computes the largest `d_key` for fixed `d_val`, `encoding`, and overhead bytes
    /// such that `AssociativeMemoryLedger::total_bytes() <= target_budget_bytes`.
    pub fn fit_key_dim_within_budget(
        d_val: usize,
        encoding: PayloadEncoding,
        fixed_overhead_bytes: usize,
        target_budget_bytes: usize,
        per_key_dim_kv_buffer_bytes: usize,
        per_key_dim_encoder_bytes: usize,
        per_key_dim_scratch_bytes: usize,
    ) -> Option<usize> {
        if d_val == 0 || target_budget_bytes <= fixed_overhead_bytes {
            return None;
        }
        let matrix_scale_overhead = match encoding {
            PayloadEncoding::QuantizedI16 | PayloadEncoding::QuantizedI8 => 8usize,
            PayloadEncoding::F64 | PayloadEncoding::F32 => 0usize,
        };
        let bytes_per_elem = match encoding {
            PayloadEncoding::F64 => 8usize,
            PayloadEncoding::F32 => 4usize,
            PayloadEncoding::QuantizedI16 => 2usize,
            PayloadEncoding::QuantizedI8 => 1usize,
        };
        let avail = target_budget_bytes.checked_sub(fixed_overhead_bytes + matrix_scale_overhead)?;
        let per_key_dim = d_val
            .saturating_mul(bytes_per_elem)
            .saturating_add(per_key_dim_kv_buffer_bytes)
            .saturating_add(per_key_dim_encoder_bytes)
            .saturating_add(per_key_dim_scratch_bytes);
        if per_key_dim == 0 {
            return None;
        }
        let d_key = avail / per_key_dim;
        if d_key == 0 {
            None
        } else {
            Some(d_key)
        }
    }

    pub fn verify_budget_match(
        candidate: &AssociativeMemoryLedger,
        reference_budget_bytes: usize,
    ) -> Result<(), String> {
        if !candidate.verify_accounting() {
            return Err(format!(
                "ledger {} failed internal byte accounting check",
                candidate.label
            ));
        }
        let total = candidate.total_bytes();
        if total > reference_budget_bytes {
            return Err(format!(
                "ledger {} exceeds budget: {} > {} bytes",
                candidate.label, total, reference_budget_bytes
            ));
        }
        Ok(())
    }
}
