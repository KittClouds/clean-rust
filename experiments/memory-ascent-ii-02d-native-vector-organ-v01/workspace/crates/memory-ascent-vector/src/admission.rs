//! Admission bounds. Every limit is checked before materialization, and every product uses
//! checked arithmetic. The envelope is the First Breath qualified envelope, not a universal limit.

use crate::error::{OrganError, Result};

/// Maximum occurrences in one generation (the inherited 4,096-occurrence population).
pub const MAX_OCCURRENCES: usize = 4096;
pub const MIN_DIMENSION: u32 = 8;
/// Principal numerical dimension of the qualified envelope. Other dimensions are refused until
/// they are separately qualified.
pub const MAX_DIMENSION: u32 = 768;
pub const DIMENSION_MULTIPLE: u32 = 8;
pub const ALLOWED_BITS: [u8; 2] = [2, 4];
/// Declared unit-norm validation tolerance on |‖v‖² − 1|. This is an input-contract tolerance
/// fixed before any measurement, not an accuracy threshold.
pub const NORM_SQUARED_TOLERANCE: f32 = 1.0e-4;
pub const MAX_TOP_K: usize = 128;
pub const MAX_SHORTLIST_DEPTH: usize = 512;
/// Conservative activation budget. It equals the historical BC1 gateway's 256 MiB Job limit, which
/// the organ must not silently exceed.
pub const ACTIVATION_BUDGET_BYTES: u64 = 256 << 20;
pub const MAX_LABEL_BYTES: usize = 64;
pub const MAX_OCCURRENCE_ID_BYTES: usize = 128;
pub const MAX_KIND_BYTES: usize = 64;

pub fn refuse(message: impl Into<String>) -> OrganError {
    OrganError::Admission(message.into())
}

pub fn validate_dimension(dimension: u32) -> Result<()> {
    if !(MIN_DIMENSION..=MAX_DIMENSION).contains(&dimension)
        || !dimension.is_multiple_of(DIMENSION_MULTIPLE)
    {
        return Err(refuse(format!(
            "dimension {dimension} is outside the qualified envelope \
             ({MIN_DIMENSION}..={MAX_DIMENSION}, multiple of {DIMENSION_MULTIPLE})"
        )));
    }
    Ok(())
}

pub fn validate_bits(bits: u8) -> Result<()> {
    if ALLOWED_BITS.contains(&bits) {
        Ok(())
    } else {
        Err(refuse(format!(
            "unsupported bit width {bits}; supported widths are 2 and 4"
        )))
    }
}

pub fn validate_label(label: &str) -> Result<()> {
    let valid = !label.is_empty()
        && label.len() <= MAX_LABEL_BYTES
        && label.bytes().all(|byte| {
            byte.is_ascii_alphanumeric() || byte == b'-' || byte == b'.' || byte == b'_'
        });
    if valid {
        Ok(())
    } else {
        Err(refuse(
            "generation label must be 1..=64 ASCII letters, digits, '-', '.' or '_'",
        ))
    }
}

pub fn validate_occurrence_fields(occurrence_id: &str, kind: &str) -> Result<()> {
    if occurrence_id.is_empty() || occurrence_id.len() > MAX_OCCURRENCE_ID_BYTES {
        return Err(refuse("occurrence identity must be 1..=128 bytes"));
    }
    if kind.is_empty() || kind.len() > MAX_KIND_BYTES {
        return Err(refuse("occurrence kind must be 1..=64 bytes"));
    }
    Ok(())
}

/// Validates the row-major population: exact length, finite values and unit norms.
pub fn validate_population(rows: usize, dimension: u32, vectors: &[f32]) -> Result<()> {
    if rows == 0 || rows > MAX_OCCURRENCES {
        return Err(refuse(format!(
            "generation must contain 1..={MAX_OCCURRENCES} occurrences, found {rows}"
        )));
    }
    let expected = rows
        .checked_mul(dimension as usize)
        .ok_or_else(|| refuse("population element count overflows"))?;
    if vectors.len() != expected {
        return Err(refuse(format!(
            "vector slab has {} values; {rows} rows of dimension {dimension} require {expected}",
            vectors.len()
        )));
    }
    for (row_index, row) in vectors.chunks_exact(dimension as usize).enumerate() {
        validate_row(row, row_index)?;
    }
    Ok(())
}

fn validate_row(row: &[f32], row_index: usize) -> Result<()> {
    if row.iter().any(|value| !value.is_finite()) {
        return Err(refuse(format!(
            "row {row_index} contains a non-finite value"
        )));
    }
    let norm_squared: f32 = row.iter().map(|value| value * value).sum();
    if (norm_squared - 1.0).abs() > NORM_SQUARED_TOLERANCE {
        return Err(refuse(format!(
            "row {row_index} is not unit-normalized (|norm|^2 = {norm_squared}); \
             the organ refuses rather than normalizing silently"
        )));
    }
    Ok(())
}

pub fn validate_query(dimension: u32, query: &[f32]) -> Result<()> {
    if query.len() != dimension as usize {
        return Err(refuse(format!(
            "query has {} values; the space requires dimension {dimension}",
            query.len()
        )));
    }
    validate_row(query, 0).map_err(|error| match error {
        OrganError::Admission(message) => OrganError::Admission(message.replace("row 0", "query")),
        other => other,
    })
}

pub fn validate_top_k(top_k: usize) -> Result<()> {
    if top_k == 0 || top_k > MAX_TOP_K {
        return Err(refuse(format!(
            "top_k must be 1..={MAX_TOP_K}, found {top_k}"
        )));
    }
    Ok(())
}

pub fn validate_depth(depth: usize, top_k: usize, rows: usize) -> Result<()> {
    if depth < top_k || depth > MAX_SHORTLIST_DEPTH || depth > rows {
        return Err(refuse(format!(
            "shortlist depth must satisfy top_k ({top_k}) <= depth <= min({MAX_SHORTLIST_DEPTH}, rows {rows}), found {depth}"
        )));
    }
    Ok(())
}

/// Conservative pre-materialization estimate of activation bytes, with checked arithmetic.
///
/// Counts packed codes, per-row scales and subject identifiers, optionally the exact f32 slab,
/// and doubles the total to cover the SQLite payload copy and owned storage made during
/// activation.
pub fn estimate_activation_bytes(
    rows: usize,
    dimension: u32,
    bits: u8,
    exact: bool,
) -> Result<u64> {
    let overflow = || refuse("activation estimate overflows");
    let rows = u64::try_from(rows).map_err(|_| overflow())?;
    let dimension = u64::from(dimension);
    let packed_bits = rows
        .checked_mul(dimension)
        .and_then(|value| value.checked_mul(u64::from(bits)))
        .ok_or_else(overflow)?;
    let packed = packed_bits.div_ceil(8);
    let ids = rows.checked_mul(8).ok_or_else(overflow)?;
    let scales = rows.checked_mul(4).ok_or_else(overflow)?;
    let mut total = packed
        .checked_add(ids)
        .and_then(|value| value.checked_add(scales))
        .ok_or_else(overflow)?;
    if exact {
        let exact_bytes = rows
            .checked_mul(dimension)
            .and_then(|value| value.checked_mul(4))
            .ok_or_else(overflow)?;
        total = total.checked_add(exact_bytes).ok_or_else(overflow)?;
    }
    let doubled = total.checked_mul(2).ok_or_else(overflow)?;
    if doubled > ACTIVATION_BUDGET_BYTES {
        return Err(refuse(format!(
            "estimated activation of {doubled} bytes exceeds the {ACTIVATION_BUDGET_BYTES}-byte budget"
        )));
    }
    Ok(doubled)
}
