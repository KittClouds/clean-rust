use abyss_contract::{compare_scores_descending, ObjectId};
use core::cmp::Ordering;

pub const MAX_EXACT_DOT_DIMENSIONS: usize = 16_384;
const DYADIC_BASE_EXPONENT: i32 = -2_148;
const DYADIC_LIMBS: usize = 66;

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct CandidateVector<'a> {
    pub id: ObjectId,
    pub values: &'a [f64],
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct ScoredCandidate {
    pub id: ObjectId,
    pub score: f64,
    pub score_bits: u64,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum NumericError {
    DimensionMismatch,
    TooManyDimensions,
    NonFiniteInput,
    ScoreOverflow,
    DuplicateCandidateId(ObjectId),
    ExactAccumulatorOverflow,
}

/// Exhaustive score under the contract's left-to-right binary64 semantics.
/// Each product and addition is a separate operation; no reduction tree,
/// parallel reassociation or fused multiply-add is part of this reference.
pub fn exhaustive_scores(
    query: &[f64],
    candidates: &[CandidateVector<'_>],
) -> Result<Vec<ScoredCandidate>, NumericError> {
    if query.len() > MAX_EXACT_DOT_DIMENSIONS {
        return Err(NumericError::TooManyDimensions);
    }
    if query.iter().any(|value| !value.is_finite()) {
        return Err(NumericError::NonFiniteInput);
    }
    let mut ids = candidates
        .iter()
        .map(|candidate| candidate.id)
        .collect::<Vec<_>>();
    ids.sort_unstable();
    if let Some(pair) = ids.windows(2).find(|pair| pair[0] == pair[1]) {
        return Err(NumericError::DuplicateCandidateId(pair[0]));
    }

    let mut scored = Vec::with_capacity(candidates.len());
    for candidate in candidates {
        if candidate.values.len() != query.len() {
            return Err(NumericError::DimensionMismatch);
        }
        if candidate.values.iter().any(|value| !value.is_finite()) {
            return Err(NumericError::NonFiniteInput);
        }
        let mut sum = 0.0_f64;
        for (&left, &right) in query.iter().zip(candidate.values) {
            let product = separate_multiply(left, right);
            if !product.is_finite() {
                return Err(NumericError::ScoreOverflow);
            }
            sum = separate_add(sum, product);
            if !sum.is_finite() {
                return Err(NumericError::ScoreOverflow);
            }
        }
        scored.push(ScoredCandidate {
            id: candidate.id,
            score: sum,
            score_bits: sum.to_bits(),
        });
    }
    scored.sort_by(|left, right| {
        compare_scores_descending(left.score, left.id, right.score, right.id)
    });
    Ok(scored)
}

#[inline(never)]
fn separate_multiply(left: f64, right: f64) -> f64 {
    left * right
}

#[inline(never)]
fn separate_add(left: f64, right: f64) -> f64 {
    left + right
}

/// Exact signed sum of binary64 products, represented as `integer * 2^-2148`.
/// The fixed limb count covers finite binary64 products summed over up to
/// 16,384 coordinates. This is a transparent verification instrument, not a
/// serving representation.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ExactDyadic {
    negative: bool,
    words: [u64; DYADIC_LIMBS],
}

impl ExactDyadic {
    fn zero() -> Self {
        Self {
            negative: false,
            words: [0; DYADIC_LIMBS],
        }
    }

    pub fn is_zero(&self) -> bool {
        self.words.iter().all(|word| *word == 0)
    }

    pub fn is_negative(&self) -> bool {
        self.negative && !self.is_zero()
    }

    /// Hexadecimal magnitude of the scaled integer, with an optional sign.
    pub fn scaled_integer_hex(&self) -> String {
        let Some(top) = self.words.iter().rposition(|word| *word != 0) else {
            return "0".to_owned();
        };
        let mut output = String::new();
        if self.negative {
            output.push('-');
        }
        output.push_str(&format!("{:x}", self.words[top]));
        for index in (0..top).rev() {
            output.push_str(&format!("{:016x}", self.words[index]));
        }
        output
    }

    fn add_product(&mut self, left: f64, right: f64) -> Result<(), NumericError> {
        let (left_negative, left_mantissa, left_exponent) = decompose_f64(left);
        let (right_negative, right_mantissa, right_exponent) = decompose_f64(right);
        if left_mantissa == 0 || right_mantissa == 0 {
            return Ok(());
        }
        let product = u128::from(left_mantissa) * u128::from(right_mantissa);
        let exponent = left_exponent + right_exponent;
        let shift = usize::try_from(exponent - DYADIC_BASE_EXPONENT)
            .map_err(|_| NumericError::ExactAccumulatorOverflow)?;
        let term = shifted_product(product, shift)?;
        self.add_signed_magnitude(left_negative ^ right_negative, &term)
    }

    fn add_signed_magnitude(
        &mut self,
        negative: bool,
        term: &[u64; DYADIC_LIMBS],
    ) -> Result<(), NumericError> {
        if term.iter().all(|word| *word == 0) {
            return Ok(());
        }
        if self.is_zero() {
            self.words.copy_from_slice(term);
            self.negative = negative;
            return Ok(());
        }
        if self.negative == negative {
            add_magnitudes(&mut self.words, term)?;
        } else {
            match compare_magnitudes(&self.words, term) {
                Ordering::Greater => subtract_magnitudes(&mut self.words, term),
                Ordering::Less => {
                    let mut replacement = *term;
                    subtract_magnitudes(&mut replacement, &self.words);
                    self.words = replacement;
                    self.negative = negative;
                }
                Ordering::Equal => {
                    self.words.fill(0);
                    self.negative = false;
                }
            }
        }
        if self.is_zero() {
            self.negative = false;
        }
        Ok(())
    }
}

impl Ord for ExactDyadic {
    fn cmp(&self, other: &Self) -> Ordering {
        match (self.is_negative(), other.is_negative()) {
            (true, false) => Ordering::Less,
            (false, true) => Ordering::Greater,
            (false, false) => compare_magnitudes(&self.words, &other.words),
            (true, true) => compare_magnitudes(&other.words, &self.words),
        }
    }
}

impl PartialOrd for ExactDyadic {
    fn partial_cmp(&self, other: &Self) -> Option<Ordering> {
        Some(self.cmp(other))
    }
}

pub fn exact_dyadic_dot(left: &[f64], right: &[f64]) -> Result<ExactDyadic, NumericError> {
    if left.len() != right.len() {
        return Err(NumericError::DimensionMismatch);
    }
    if left.len() > MAX_EXACT_DOT_DIMENSIONS {
        return Err(NumericError::TooManyDimensions);
    }
    if left.iter().chain(right).any(|value| !value.is_finite()) {
        return Err(NumericError::NonFiniteInput);
    }
    let mut exact = ExactDyadic::zero();
    for (&a, &b) in left.iter().zip(right) {
        exact.add_product(a, b)?;
    }
    Ok(exact)
}

fn decompose_f64(value: f64) -> (bool, u64, i32) {
    let bits = value.to_bits();
    let negative = bits >> 63 != 0;
    let exponent_bits = ((bits >> 52) & 0x7ff) as i32;
    let fraction = bits & ((1_u64 << 52) - 1);
    if exponent_bits == 0 {
        (negative, fraction, -1_074)
    } else {
        (negative, (1_u64 << 52) | fraction, exponent_bits - 1_075)
    }
}

fn shifted_product(product: u128, shift: usize) -> Result<[u64; DYADIC_LIMBS], NumericError> {
    let mut words = [0_u64; DYADIC_LIMBS];
    let index = shift / 64;
    let offset = shift % 64;
    let low = product as u64;
    let high = (product >> 64) as u64;
    if index >= DYADIC_LIMBS {
        return Err(NumericError::ExactAccumulatorOverflow);
    }
    words[index] = low << offset;
    if offset == 0 {
        if index + 1 >= DYADIC_LIMBS && high != 0 {
            return Err(NumericError::ExactAccumulatorOverflow);
        }
        if index + 1 < DYADIC_LIMBS {
            words[index + 1] = high;
        }
    } else {
        if index + 1 >= DYADIC_LIMBS && (low >> (64 - offset) != 0 || high != 0) {
            return Err(NumericError::ExactAccumulatorOverflow);
        }
        if index + 1 < DYADIC_LIMBS {
            words[index + 1] = (low >> (64 - offset)) | (high << offset);
        }
        if high >> (64 - offset) != 0 {
            if index + 2 >= DYADIC_LIMBS {
                return Err(NumericError::ExactAccumulatorOverflow);
            }
            words[index + 2] = high >> (64 - offset);
        }
    }
    Ok(words)
}

fn compare_magnitudes(left: &[u64; DYADIC_LIMBS], right: &[u64; DYADIC_LIMBS]) -> Ordering {
    for index in (0..DYADIC_LIMBS).rev() {
        match left[index].cmp(&right[index]) {
            Ordering::Equal => {}
            different => return different,
        }
    }
    Ordering::Equal
}

fn add_magnitudes(
    destination: &mut [u64; DYADIC_LIMBS],
    addend: &[u64; DYADIC_LIMBS],
) -> Result<(), NumericError> {
    let mut carry = false;
    for (left, right) in destination.iter_mut().zip(addend) {
        let (sum, first_carry) = left.overflowing_add(*right);
        let (sum, second_carry) = sum.overflowing_add(u64::from(carry));
        *left = sum;
        carry = first_carry || second_carry;
    }
    if carry {
        Err(NumericError::ExactAccumulatorOverflow)
    } else {
        Ok(())
    }
}

fn subtract_magnitudes(destination: &mut [u64; DYADIC_LIMBS], subtrahend: &[u64; DYADIC_LIMBS]) {
    let mut borrow = false;
    for (left, right) in destination.iter_mut().zip(subtrahend) {
        let (difference, first_borrow) = left.overflowing_sub(*right);
        let (difference, second_borrow) = difference.overflowing_sub(u64::from(borrow));
        *left = difference;
        borrow = first_borrow || second_borrow;
    }
    debug_assert!(!borrow, "subtrahend must not exceed destination");
}

#[cfg(test)]
mod tests {
    use super::*;
    use abyss_contract::NamespaceId;

    fn id(local: u64) -> ObjectId {
        ObjectId {
            namespace: NamespaceId(1),
            local,
        }
    }

    #[test]
    fn separate_binary64_contract_and_exact_real_sum_are_distinct() {
        let query = [1.0, 1.0, 1.0];
        let candidates = [
            CandidateVector {
                id: id(1),
                values: &[1.0e16, 1.0, -1.0e16],
            },
            CandidateVector {
                id: id(2),
                values: &[0.0, 0.0, 0.0],
            },
        ];
        let scores = exhaustive_scores(&query, &candidates).unwrap();
        assert_eq!(scores[0].score, 0.0);
        assert_eq!(scores[1].score, 0.0);
        assert_eq!(scores[0].id, id(1));
        let exact = exact_dyadic_dot(&query, candidates[0].values).unwrap();
        assert_eq!(exact.cmp(&ExactDyadic::zero()), Ordering::Greater);
        assert_eq!(exact.scaled_integer_hex(), format!("1{}", "0".repeat(537)));
    }

    #[test]
    fn exact_dyadic_handles_subnormals_signs_and_large_products() {
        let smallest_subnormal = f64::from_bits(1);
        let twice = exact_dyadic_dot(&[smallest_subnormal], &[2.0]).unwrap();
        assert_eq!(twice.scaled_integer_hex(), format!("8{}", "0".repeat(268)));
        let negative = exact_dyadic_dot(&[-0.5, 3.0], &[2.0, -1.0]).unwrap();
        assert!(negative.is_negative());
        let large = exact_dyadic_dot(&[f64::MAX], &[f64::MAX]).unwrap();
        assert!(!large.is_negative());
        assert!(!large.is_zero());
    }

    #[test]
    fn deterministic_score_order_and_failures() {
        let query = [1.0, 0.0];
        let candidates = [
            CandidateVector {
                id: id(9),
                values: &[2.0, 0.0],
            },
            CandidateVector {
                id: id(3),
                values: &[2.0, 1.0],
            },
            CandidateVector {
                id: id(2),
                values: &[1.0, 0.0],
            },
        ];
        let result = exhaustive_scores(&query, &candidates).unwrap();
        assert_eq!(
            result.iter().map(|row| row.id.local).collect::<Vec<_>>(),
            [3, 9, 2]
        );
        assert!(exhaustive_scores(
            &[f64::MAX],
            &[CandidateVector {
                id: id(1),
                values: &[2.0]
            }]
        )
        .is_err());
        assert_eq!(
            exhaustive_scores(
                &[1.0],
                &[CandidateVector {
                    id: id(1),
                    values: &[f64::NAN]
                }]
            ),
            Err(NumericError::NonFiniteInput)
        );
        assert_eq!(
            exact_dyadic_dot(&[1.0], &[1.0, 2.0]),
            Err(NumericError::DimensionMismatch)
        );
    }
}
