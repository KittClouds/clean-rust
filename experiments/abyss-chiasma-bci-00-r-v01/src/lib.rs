#![forbid(unsafe_code)]

use core::fmt;

pub type SourceId = [u8; 32];

#[derive(Clone, Copy, Debug)]
pub struct SourceSnapshot<'a> {
    pub source_id: SourceId,
    pub generation: u64,
    pub rows: u32,
    pub dimensions: u32,
    pub values_bits: &'a [u32],
}

impl<'a> SourceSnapshot<'a> {
    pub fn new(
        source_id: SourceId,
        generation: u64,
        rows: u32,
        dimensions: u32,
        values_bits: &'a [u32],
    ) -> Result<Self, MutationError> {
        let snapshot = Self {
            source_id,
            generation,
            rows,
            dimensions,
            values_bits,
        };
        snapshot.validate()?;
        Ok(snapshot)
    }

    fn validate(&self) -> Result<(), MutationError> {
        if self.rows == 0 || self.dimensions == 0 {
            return Err(MutationError::InvalidShape);
        }
        let expected = (self.rows as usize)
            .checked_mul(self.dimensions as usize)
            .ok_or(MutationError::InvalidShape)?;
        if expected != self.values_bits.len() {
            return Err(MutationError::InvalidShape);
        }
        if self
            .values_bits
            .iter()
            .any(|bits| !f32::from_bits(*bits).is_finite())
        {
            return Err(MutationError::NonFiniteSourceValue);
        }
        Ok(())
    }

    fn row_bits(&self, row_id: u32) -> Result<&'a [u32], MutationError> {
        if row_id >= self.rows {
            return Err(MutationError::RowOutOfRange);
        }
        let width = self.dimensions as usize;
        let start = (row_id as usize)
            .checked_mul(width)
            .ok_or(MutationError::InvalidShape)?;
        let end = start
            .checked_add(width)
            .ok_or(MutationError::InvalidShape)?;
        self.values_bits
            .get(start..end)
            .ok_or(MutationError::InvalidShape)
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct RowEdit {
    pub row_id: u32,
    pub old_bits: Vec<u32>,
    pub new_bits: Vec<u32>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct MutationReceipt {
    pub source_id: SourceId,
    pub from_generation: u64,
    pub to_generation: u64,
    pub edits: Vec<RowEdit>,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct RowMutationBound {
    row_id: u32,
    realized_l1_upper: f64,
    coordinate_bits_changed: u32,
}

impl RowMutationBound {
    pub fn row_id(&self) -> u32 {
        self.row_id
    }

    pub fn realized_l1_upper(&self) -> f64 {
        self.realized_l1_upper
    }

    pub fn coordinate_bits_changed(&self) -> u32 {
        self.coordinate_bits_changed
    }
}

#[derive(Clone, Debug, PartialEq)]
pub struct MutationCertificate {
    source_id: SourceId,
    from_generation: u64,
    to_generation: u64,
    dimensions: u32,
    row_bounds: Vec<RowMutationBound>,
}

impl MutationCertificate {
    pub fn source_id(&self) -> SourceId {
        self.source_id
    }

    pub fn from_generation(&self) -> u64 {
        self.from_generation
    }

    pub fn to_generation(&self) -> u64 {
        self.to_generation
    }

    pub fn dimensions(&self) -> u32 {
        self.dimensions
    }

    pub fn row_bounds(&self) -> &[RowMutationBound] {
        &self.row_bounds
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum MutationError {
    InvalidShape,
    NonFiniteSourceValue,
    NonFiniteReceiptValue,
    SourceIdentityMismatch,
    StaleGeneration,
    GenerationNotSuccessor,
    GenerationOverflow,
    RowsOrDimensionsChanged,
    NonCanonicalRows,
    RowOutOfRange,
    EditDimensionMismatch,
    ReceiptSnapshotMismatch,
    UnreportedMutation,
    InvalidBound,
    BoundOverflow,
    QueryDimensionMismatch,
    RowBoundMissing,
}

impl fmt::Display for MutationError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{self:?}")
    }
}

impl std::error::Error for MutationError {}

/// Certify one complete source-generation transition over stored binary32 values.
///
/// The certificate is a numerical enclosure, not an authenticity proof. The
/// caller must obtain the before/after snapshots and generation identity from
/// an admitted source and bind publication/authority separately.
pub fn certify_transition(
    before: SourceSnapshot<'_>,
    after: SourceSnapshot<'_>,
    receipt: &MutationReceipt,
) -> Result<MutationCertificate, MutationError> {
    before.validate()?;
    after.validate()?;

    if before.source_id != after.source_id || receipt.source_id != before.source_id {
        return Err(MutationError::SourceIdentityMismatch);
    }
    if before.rows != after.rows || before.dimensions != after.dimensions {
        return Err(MutationError::RowsOrDimensionsChanged);
    }
    if receipt.from_generation != before.generation {
        return Err(MutationError::StaleGeneration);
    }
    let expected_to = before
        .generation
        .checked_add(1)
        .ok_or(MutationError::GenerationOverflow)?;
    if after.generation != expected_to || receipt.to_generation != expected_to {
        return Err(MutationError::GenerationNotSuccessor);
    }

    let mut prior_row = None;
    for edit in &receipt.edits {
        if prior_row.is_some_and(|previous| edit.row_id <= previous) {
            return Err(MutationError::NonCanonicalRows);
        }
        prior_row = Some(edit.row_id);
        if edit.row_id >= before.rows {
            return Err(MutationError::RowOutOfRange);
        }
        if edit.old_bits.len() != before.dimensions as usize
            || edit.new_bits.len() != before.dimensions as usize
        {
            return Err(MutationError::EditDimensionMismatch);
        }
        if edit
            .old_bits
            .iter()
            .chain(&edit.new_bits)
            .any(|bits| !f32::from_bits(*bits).is_finite())
        {
            return Err(MutationError::NonFiniteReceiptValue);
        }
        if edit.old_bits.as_slice() != before.row_bits(edit.row_id)?
            || edit.new_bits.as_slice() != after.row_bits(edit.row_id)?
        {
            return Err(MutationError::ReceiptSnapshotMismatch);
        }
    }

    // Completeness gate: a changed row omitted from the receipt cannot inherit
    // a mutation bound. The receipt rows are sorted, so this is a linear scan.
    let mut edit_index = 0usize;
    for row_id in 0..before.rows {
        let listed = receipt
            .edits
            .get(edit_index)
            .is_some_and(|edit| edit.row_id == row_id);
        if listed {
            edit_index += 1;
        } else if before.row_bits(row_id)? != after.row_bits(row_id)? {
            return Err(MutationError::UnreportedMutation);
        }
    }

    let mut row_bounds = Vec::with_capacity(receipt.edits.len());
    for edit in &receipt.edits {
        let mut l1_upper = 0.0;
        let mut changed = 0u32;
        for (&old_bits, &new_bits) in edit.old_bits.iter().zip(&edit.new_bits) {
            if old_bits != new_bits {
                changed = changed.checked_add(1).ok_or(MutationError::InvalidShape)?;
            }
            let old = f64::from(f32::from_bits(old_bits));
            let new = f64::from(f32::from_bits(new_bits));
            let rounded_difference = (new - old).abs();
            if !rounded_difference.is_finite() {
                return Err(MutationError::BoundOverflow);
            }
            let coordinate_upper = if rounded_difference == 0.0 {
                0.0
            } else {
                next_up_nonnegative(rounded_difference)?
            };
            l1_upper = outward_add_nonnegative(l1_upper, coordinate_upper)?;
        }
        row_bounds.push(RowMutationBound {
            row_id: edit.row_id,
            realized_l1_upper: l1_upper,
            coordinate_bits_changed: changed,
        });
    }

    Ok(MutationCertificate {
        source_id: before.source_id,
        from_generation: before.generation,
        to_generation: after.generation,
        dimensions: before.dimensions,
        row_bounds,
    })
}

/// Bound |q dot (x_after - x_before)| using ||q||_infinity times the realized
/// L1 mutation bound. Query values are stored f32 bits and promoted exactly.
pub fn score_delta_upper(
    certificate: &MutationCertificate,
    row_id: u32,
    query_bits: &[u32],
) -> Result<f64, MutationError> {
    if query_bits.len() != certificate.dimensions as usize {
        return Err(MutationError::QueryDimensionMismatch);
    }
    if query_bits
        .iter()
        .any(|bits| !f32::from_bits(*bits).is_finite())
    {
        return Err(MutationError::NonFiniteReceiptValue);
    }
    let row_bound = certificate
        .row_bounds
        .iter()
        .find(|bound| bound.row_id == row_id)
        .ok_or(MutationError::RowBoundMissing)?;
    if !row_bound.realized_l1_upper.is_finite() || row_bound.realized_l1_upper < 0.0 {
        return Err(MutationError::InvalidBound);
    }
    let q_inf = query_bits
        .iter()
        .map(|bits| f64::from(f32::from_bits(*bits)).abs())
        .fold(0.0f64, f64::max);
    outward_mul_nonnegative(q_inf, row_bound.realized_l1_upper)
}

/// Conservatively extend an existing row-level L1 allowance across receipts.
pub fn accumulate_l1_upper(existing: f64, additional: f64) -> Result<f64, MutationError> {
    outward_add_nonnegative(existing, additional)
}

fn next_up_nonnegative(value: f64) -> Result<f64, MutationError> {
    if !value.is_finite() || value < 0.0 {
        return Err(MutationError::InvalidBound);
    }
    let next_bits = if value == 0.0 {
        1
    } else {
        value
            .to_bits()
            .checked_add(1)
            .ok_or(MutationError::BoundOverflow)?
    };
    let next = f64::from_bits(next_bits);
    if next.is_finite() {
        Ok(next)
    } else {
        Err(MutationError::BoundOverflow)
    }
}

fn outward_add_nonnegative(a: f64, b: f64) -> Result<f64, MutationError> {
    if !a.is_finite() || !b.is_finite() || a < 0.0 || b < 0.0 {
        return Err(MutationError::InvalidBound);
    }
    if a == 0.0 {
        return Ok(b);
    }
    if b == 0.0 {
        return Ok(a);
    }
    let sum = a + b;
    if !sum.is_finite() {
        return Err(MutationError::BoundOverflow);
    }
    next_up_nonnegative(sum)
}

fn outward_mul_nonnegative(a: f64, b: f64) -> Result<f64, MutationError> {
    if !a.is_finite() || !b.is_finite() || a < 0.0 || b < 0.0 {
        return Err(MutationError::InvalidBound);
    }
    if a == 0.0 || b == 0.0 {
        return Ok(0.0);
    }
    let product = a * b;
    if !product.is_finite() {
        return Err(MutationError::BoundOverflow);
    }
    next_up_nonnegative(product)
}

#[cfg(test)]
mod tests {
    use super::*;

    const SOURCE: SourceId = [0x42; 32];

    fn transition(
        old: &[u32],
        new: &[u32],
        from: u64,
        to: u64,
        edits: Vec<RowEdit>,
    ) -> Result<MutationCertificate, MutationError> {
        let dimensions = old.len() as u32;
        let before = SourceSnapshot::new(SOURCE, from, 1, dimensions, old)?;
        let after = SourceSnapshot::new(SOURCE, to, 1, dimensions, new)?;
        let receipt = MutationReceipt {
            source_id: SOURCE,
            from_generation: from,
            to_generation: to,
            edits,
        };
        certify_transition(before, after, &receipt)
    }

    fn row_edit(row_id: u32, old: &[u32], new: &[u32]) -> RowEdit {
        RowEdit {
            row_id,
            old_bits: old.to_vec(),
            new_bits: new.to_vec(),
        }
    }

    #[test]
    fn requested_f32_delta_is_replaced_by_realized_stored_change() {
        let old = 1.0f32;
        let requested = 9.0e-8f32;
        let new = old + requested;
        assert_eq!(new.to_bits(), 0x3f80_0001);
        let cert = transition(
            &[old.to_bits()],
            &[new.to_bits()],
            41,
            42,
            vec![row_edit(0, &[old.to_bits()], &[new.to_bits()])],
        )
        .unwrap();
        let bound = cert.row_bounds[0].realized_l1_upper;
        assert!(bound > f64::from(requested));
        assert!(bound >= 1.0 / 8_388_608.0);
        let score = score_delta_upper(&cert, 0, &[1.0f32.to_bits()]).unwrap();
        assert!(score >= bound);
    }

    #[test]
    fn delta_that_rounds_to_zero_has_zero_realized_bound() {
        let old = 1.0f32;
        let requested = 1.0e-8f32;
        let new = old + requested;
        assert_eq!(new.to_bits(), old.to_bits());
        let cert = transition(
            &[old.to_bits()],
            &[new.to_bits()],
            41,
            42,
            vec![row_edit(0, &[old.to_bits()], &[new.to_bits()])],
        )
        .unwrap();
        assert_eq!(cert.row_bounds[0].realized_l1_upper, 0.0);
        assert_eq!(
            score_delta_upper(&cert, 0, &[1.0f32.to_bits()]).unwrap(),
            0.0
        );
    }

    #[test]
    fn cancellation_still_has_a_positive_l1_and_score_enclosure() {
        let old = [1.0f32.to_bits(), (-1.0f32).to_bits()];
        let new = [
            (1.0f32 + 9.0e-8f32).to_bits(),
            (-1.0f32 - 9.0e-8f32).to_bits(),
        ];
        let cert = transition(&old, &new, 41, 42, vec![row_edit(0, &old, &new)]).unwrap();
        assert!(cert.row_bounds[0].realized_l1_upper > 0.0);
        assert!(score_delta_upper(&cert, 0, &[1.0f32.to_bits(), 1.0f32.to_bits()]).unwrap() > 0.0);
    }

    #[test]
    fn subnormal_realized_change_is_enclosed() {
        let cert = transition(&[0], &[1], 41, 42, vec![row_edit(0, &[0], &[1])]).unwrap();
        assert!(cert.row_bounds[0].realized_l1_upper > f64::from(f32::from_bits(1)));
    }

    #[test]
    fn finite_extreme_difference_stays_finite() {
        let old = f32::MAX.to_bits();
        let new = (-f32::MAX).to_bits();
        let cert = transition(&[old], &[new], 41, 42, vec![row_edit(0, &[old], &[new])]).unwrap();
        assert!(cert.row_bounds[0].realized_l1_upper.is_finite());
        assert!(score_delta_upper(&cert, 0, &[f32::MAX.to_bits()])
            .unwrap()
            .is_finite());
    }

    #[test]
    fn stale_generation_and_source_identity_fail_closed() {
        let old = 1.0f32.to_bits();
        let new = 2.0f32.to_bits();
        let before_values = [old];
        let after_values = [new];
        let before = SourceSnapshot::new(SOURCE, 41, 1, 1, &before_values).unwrap();
        let after = SourceSnapshot::new(SOURCE, 42, 1, 1, &after_values).unwrap();
        let stale_receipt = MutationReceipt {
            source_id: SOURCE,
            from_generation: 40,
            to_generation: 42,
            edits: vec![row_edit(0, &[old], &[new])],
        };
        assert_eq!(
            certify_transition(before, after, &stale_receipt),
            Err(MutationError::StaleGeneration)
        );
        let before = SourceSnapshot::new(SOURCE, 41, 1, 1, &before_values).unwrap();
        let other_after_values = [new];
        let after = SourceSnapshot::new([0x43; 32], 42, 1, 1, &other_after_values).unwrap();
        let receipt = MutationReceipt {
            source_id: SOURCE,
            from_generation: 41,
            to_generation: 42,
            edits: vec![row_edit(0, &[old], &[new])],
        };
        assert_eq!(
            certify_transition(before, after, &receipt),
            Err(MutationError::SourceIdentityMismatch)
        );
    }

    #[test]
    fn unreported_changed_row_fails_closed() {
        let before_values = [1.0f32.to_bits(), 2.0f32.to_bits()];
        let after_values = [1.0f32.to_bits(), 3.0f32.to_bits()];
        let before = SourceSnapshot::new(SOURCE, 41, 2, 1, &before_values).unwrap();
        let after = SourceSnapshot::new(SOURCE, 42, 2, 1, &after_values).unwrap();
        let receipt = MutationReceipt {
            source_id: SOURCE,
            from_generation: 41,
            to_generation: 42,
            edits: vec![],
        };
        assert_eq!(
            certify_transition(before, after, &receipt),
            Err(MutationError::UnreportedMutation)
        );
    }

    #[test]
    fn complete_multirow_receipt_returns_per_row_bounds() {
        let before_values = [1.0f32.to_bits(), 2.0f32.to_bits()];
        let after_values = [1.5f32.to_bits(), 3.0f32.to_bits()];
        let before = SourceSnapshot::new(SOURCE, 41, 2, 1, &before_values).unwrap();
        let after = SourceSnapshot::new(SOURCE, 42, 2, 1, &after_values).unwrap();
        let receipt = MutationReceipt {
            source_id: SOURCE,
            from_generation: 41,
            to_generation: 42,
            edits: vec![
                row_edit(0, &[before_values[0]], &[after_values[0]]),
                row_edit(1, &[before_values[1]], &[after_values[1]]),
            ],
        };
        let certificate = certify_transition(before, after, &receipt).unwrap();
        assert_eq!(certificate.row_bounds.len(), 2);
        assert_eq!(certificate.row_bounds[0].row_id, 0);
        assert_eq!(certificate.row_bounds[1].row_id, 1);
        assert!(certificate.row_bounds[0].realized_l1_upper >= 0.5);
        assert!(certificate.row_bounds[1].realized_l1_upper >= 1.0);
        assert!(score_delta_upper(&certificate, 1, &[2.0f32.to_bits()]).unwrap() >= 2.0);
    }

    #[test]
    fn generation_skip_and_overflow_fail_closed() {
        let old = [1.0f32.to_bits()];
        let new = [2.0f32.to_bits()];
        let before = SourceSnapshot::new(SOURCE, 41, 1, 1, &old).unwrap();
        let skipped_after = SourceSnapshot::new(SOURCE, 43, 1, 1, &new).unwrap();
        let skipped_receipt = MutationReceipt {
            source_id: SOURCE,
            from_generation: 41,
            to_generation: 43,
            edits: vec![row_edit(0, &old, &new)],
        };
        assert_eq!(
            certify_transition(before, skipped_after, &skipped_receipt),
            Err(MutationError::GenerationNotSuccessor)
        );

        let max_before = SourceSnapshot::new(SOURCE, u64::MAX, 1, 1, &old).unwrap();
        let wrapped_after = SourceSnapshot::new(SOURCE, 0, 1, 1, &new).unwrap();
        let wrapped_receipt = MutationReceipt {
            source_id: SOURCE,
            from_generation: u64::MAX,
            to_generation: 0,
            edits: vec![row_edit(0, &old, &new)],
        };
        assert_eq!(
            certify_transition(max_before, wrapped_after, &wrapped_receipt),
            Err(MutationError::GenerationOverflow)
        );
    }

    #[test]
    fn duplicate_or_out_of_order_rows_fail_closed() {
        let before_values = [1.0f32.to_bits(), 2.0f32.to_bits()];
        let after_values = [1.5f32.to_bits(), 2.5f32.to_bits()];
        let before = SourceSnapshot::new(SOURCE, 41, 2, 1, &before_values).unwrap();
        let after = SourceSnapshot::new(SOURCE, 42, 2, 1, &after_values).unwrap();
        let receipt = MutationReceipt {
            source_id: SOURCE,
            from_generation: 41,
            to_generation: 42,
            edits: vec![
                row_edit(1, &[2.0f32.to_bits()], &[2.5f32.to_bits()]),
                row_edit(0, &[1.0f32.to_bits()], &[1.5f32.to_bits()]),
            ],
        };
        assert_eq!(
            certify_transition(before, after, &receipt),
            Err(MutationError::NonCanonicalRows)
        );
    }

    #[test]
    fn nonfinite_and_dimension_mismatch_fail_closed() {
        assert_eq!(
            SourceSnapshot::new(SOURCE, 41, 1, 1, &[f32::NAN.to_bits()]).err(),
            Some(MutationError::NonFiniteSourceValue)
        );
        let old = 1.0f32.to_bits();
        let new = 2.0f32.to_bits();
        let cert = transition(&[old], &[new], 41, 42, vec![row_edit(0, &[old], &[new])]).unwrap();
        assert_eq!(
            score_delta_upper(&cert, 0, &[1.0f32.to_bits(), 2.0f32.to_bits()]),
            Err(MutationError::QueryDimensionMismatch)
        );
        assert_eq!(
            score_delta_upper(&cert, 0, &[f32::INFINITY.to_bits()]),
            Err(MutationError::NonFiniteReceiptValue)
        );
    }

    #[test]
    fn repeated_bounds_accumulate_outward_and_noop_is_exact() {
        let one_step = 1.0 / 8_388_608.0;
        let bound = accumulate_l1_upper(one_step, one_step).unwrap();
        assert!(bound >= 2.0 * one_step);
        assert_eq!(accumulate_l1_upper(bound, 0.0).unwrap(), bound);
        assert_eq!(accumulate_l1_upper(0.0, 0.0).unwrap(), 0.0);
    }
}
