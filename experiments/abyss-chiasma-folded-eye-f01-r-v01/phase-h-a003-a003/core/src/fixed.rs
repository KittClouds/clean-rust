use core::fmt;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum FixedError {
    NonFiniteInput,
    WidthOverflow,
    DimensionMismatch,
    InvalidEdit,
    DuplicateEdit,
    UnsortedEdit,
}

impl fmt::Display for FixedError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{self:?}")
    }
}

/// Exact signed fixed-point integer stored in native 64-bit limbs.
/// `WORDS=10` is the 640-bit score body; `WORDS=9` is the 576-bit body.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Fixed<const WORDS: usize> {
    limbs: [u64; WORDS],
}

impl<const WORDS: usize> Fixed<WORDS> {
    const SIGN: u64 = 1u64 << 63;

    pub const fn zero() -> Self {
        Self { limbs: [0; WORDS] }
    }

    #[cfg(test)]
    pub fn from_raw_for_test(limbs: [u64; WORDS]) -> Self {
        Self { limbs }
    }

    pub fn is_negative(&self) -> bool {
        WORDS != 0 && (self.limbs[WORDS - 1] & Self::SIGN) != 0
    }

    pub fn is_zero(&self) -> bool {
        self.limbs.iter().all(|&word| word == 0)
    }

    pub fn cmp_signed(&self, rhs: &Self) -> core::cmp::Ordering {
        use core::cmp::Ordering;
        let left_negative = self.is_negative();
        let right_negative = rhs.is_negative();
        if left_negative != right_negative {
            return if left_negative { Ordering::Less } else { Ordering::Greater };
        }
        for i in (0..WORDS).rev() {
            match self.limbs[i].cmp(&rhs.limbs[i]) {
                Ordering::Equal => {}
                different => return different,
            }
        }
        Ordering::Equal
    }

    fn cmp_unsigned_words(a: &[u64; WORDS], b: &[u64; WORDS]) -> core::cmp::Ordering {
        for i in (0..WORDS).rev() {
            match a[i].cmp(&b[i]) {
                core::cmp::Ordering::Equal => {}
                different => return different,
            }
        }
        core::cmp::Ordering::Equal
    }

    fn subtract_unsigned_words(a: &[u64; WORDS], b: &[u64; WORDS]) -> [u64; WORDS] {
        let mut out = [0u64; WORDS];
        let mut borrow = false;
        for i in 0..WORDS {
            let (first, b0) = a[i].overflowing_sub(b[i]);
            let (value, b1) = first.overflowing_sub(u64::from(borrow));
            out[i] = value;
            borrow = b0 || b1;
        }
        out
    }

    fn magnitude_is_signed_representable(mag: &[u64; WORDS], negative: bool) -> bool {
        if WORDS == 0 {
            return mag.iter().all(|&word| word == 0);
        }
        let top = mag[WORDS - 1];
        if negative {
            top < Self::SIGN || (top == Self::SIGN && mag[..WORDS - 1].iter().all(|&word| word == 0))
        } else {
            top < Self::SIGN
        }
    }

    pub fn pow2(bit: usize) -> Result<Self, FixedError> {
        if bit >= WORDS.saturating_mul(64) {
            return Err(FixedError::WidthOverflow);
        }
        let mut limbs = [0u64; WORDS];
        limbs[bit / 64] = 1u64 << (bit % 64);
        let value = Self { limbs };
        if value.is_negative() {
            Err(FixedError::WidthOverflow)
        } else {
            Ok(value)
        }
    }

    /// Conservative RN32 error in product-grid units (2^-298).
    pub fn rn32_error_bound(&self) -> Result<Self, FixedError> {
        let mag = self.unsigned_magnitude();
        let mut top = None;
        for i in (0..WORDS).rev() {
            if mag[i] != 0 {
                top = Some(i * 64 + (63 - mag[i].leading_zeros() as usize));
                break;
            }
        }
        let bit = top.map_or(148, |h| 148.max(h.saturating_sub(24)));
        Self::pow2(bit)
    }

    /// Exact RN32 overflow midpoint on the 2^-298 score grid: 2^128 - 2^103.
    pub fn rn32_overflow_midpoint() -> Result<Self, FixedError> {
        Self::pow2(426)?.sub(Self::pow2(401)?)
    }

    pub fn add(self, rhs: Self) -> Result<Self, FixedError> {
        let left_negative = self.is_negative();
        let right_negative = rhs.is_negative();
        let mut out = [0u64; WORDS];
        let mut carry = false;
        for i in 0..WORDS {
            let (sum0, c0) = self.limbs[i].overflowing_add(rhs.limbs[i]);
            let (sum, c1) = sum0.overflowing_add(u64::from(carry));
            out[i] = sum;
            carry = c0 || c1;
        }
        let value = Self { limbs: out };
        if left_negative == right_negative && value.is_negative() != left_negative {
            return Err(FixedError::WidthOverflow);
        }
        Ok(value)
    }

    pub fn sub(self, rhs: Self) -> Result<Self, FixedError> {
        let left_negative = self.is_negative();
        let right_negative = rhs.is_negative();
        let mut out = [0u64; WORDS];
        let mut borrow = false;
        for i in 0..WORDS {
            let (difference0, b0) = self.limbs[i].overflowing_sub(rhs.limbs[i]);
            let (difference, b1) = difference0.overflowing_sub(u64::from(borrow));
            out[i] = difference;
            borrow = b0 || b1;
        }
        let value = Self { limbs: out };
        if left_negative != right_negative && value.is_negative() != left_negative {
            return Err(FixedError::WidthOverflow);
        }
        Ok(value)
    }

    fn twos_complement(self) -> Self {
        let mut out = self.limbs;
        let mut carry = true;
        for limb in &mut out {
            let (value, overflow) = (!*limb).overflowing_add(u64::from(carry));
            *limb = value;
            carry = overflow;
        }
        Self { limbs: out }
    }

    fn unsigned_magnitude(&self) -> [u64; WORDS] {
        if self.is_negative() {
            (*self).twos_complement().limbs
        } else {
            self.limbs
        }
    }

    fn decode(bits: u32) -> Result<(bool, u32, usize), FixedError> {
        let exponent = ((bits >> 23) & 0xff) as usize;
        let fraction = bits & 0x007f_ffff;
        if exponent == 0xff {
            return Err(FixedError::NonFiniteInput);
        }
        if exponent == 0 {
            Ok(((bits >> 31) != 0, fraction, 0))
        } else {
            Ok(((bits >> 31) != 0, 0x0080_0000 | fraction, exponent - 1))
        }
    }

    fn add_unsigned_product(words: &mut [u64; WORDS], product: u64, shift: usize) -> Result<(), FixedError> {
        if product == 0 {
            return Ok(());
        }
        let word = shift / 64;
        if word >= WORDS {
            return Err(FixedError::WidthOverflow);
        }
        let offset = shift % 64;
        let shifted = (product as u128) << offset;
        let parts = [shifted as u64, (shifted >> 64) as u64];
        let mut carry = false;
        for (part_index, part) in parts.into_iter().enumerate() {
            let index = word + part_index;
            if index >= WORDS {
                if part != 0 || carry {
                    return Err(FixedError::WidthOverflow);
                }
                continue;
            }
            let (sum0, c0) = words[index].overflowing_add(part);
            let (sum, c1) = sum0.overflowing_add(u64::from(carry));
            words[index] = sum;
            carry = c0 || c1;
        }
        let mut index = word + 2;
        while carry {
            if index >= WORDS {
                return Err(FixedError::WidthOverflow);
            }
            let (sum, next) = words[index].overflowing_add(1);
            words[index] = sum;
            carry = next;
            index += 1;
        }
        Ok(())
    }

    fn apply_signed_product(&mut self, product: u64, shift: usize, negative: bool) -> Result<(), FixedError> {
        if WORDS < 9 {
            return Err(FixedError::WidthOverflow);
        }
        if product == 0 {
            return Ok(());
        }
        let before_negative = self.is_negative();
        let word = shift / 64;
        if word >= WORDS {
            return Err(FixedError::WidthOverflow);
        }
        let offset = shift % 64;
        let shifted = (product as u128) << offset;
        let parts = [shifted as u64, (shifted >> 64) as u64];
        let mut carry_or_borrow = false;
        for (part_index, part) in parts.into_iter().enumerate() {
            let index = word + part_index;
            if index >= WORDS {
                // Modular carry is discarded just as in two's-complement addition;
                // the signed overflow test below decides whether it was admissible.
                continue;
            }
            if negative {
                let (difference0, b0) = self.limbs[index].overflowing_sub(part);
                let (difference, b1) = difference0.overflowing_sub(u64::from(carry_or_borrow));
                self.limbs[index] = difference;
                carry_or_borrow = b0 || b1;
            } else {
                let (sum0, c0) = self.limbs[index].overflowing_add(part);
                let (sum, c1) = sum0.overflowing_add(u64::from(carry_or_borrow));
                self.limbs[index] = sum;
                carry_or_borrow = c0 || c1;
            }
        }
        let mut index = word + 2;
        while carry_or_borrow && index < WORDS {
            if negative {
                let (value, borrow) = self.limbs[index].overflowing_sub(1);
                self.limbs[index] = value;
                carry_or_borrow = borrow;
            } else {
                let (value, carry) = self.limbs[index].overflowing_add(1);
                self.limbs[index] = value;
                carry_or_borrow = carry;
            }
            index += 1;
        }
        let after_negative = self.is_negative();
        if before_negative == negative && after_negative != before_negative {
            return Err(FixedError::WidthOverflow);
        }
        Ok(())
    }

    pub fn product(a_bits: u32, b_bits: u32) -> Result<Self, FixedError> {
        let (a_sign, a_mantissa, a_shift) = Self::decode(a_bits)?;
        let (b_sign, b_mantissa, b_shift) = Self::decode(b_bits)?;
        let product = (a_mantissa as u64) * (b_mantissa as u64);
        let mut out = Self::zero();
        out.apply_signed_product(product, a_shift + b_shift, a_sign ^ b_sign)?;
        Ok(out)
    }

    pub fn add_product(mut self, a_bits: u32, b_bits: u32) -> Result<Self, FixedError> {
        let (a_sign, a_mantissa, a_shift) = Self::decode(a_bits)?;
        let (b_sign, b_mantissa, b_shift) = Self::decode(b_bits)?;
        self.apply_signed_product(
            (a_mantissa as u64) * (b_mantissa as u64),
            a_shift + b_shift,
            a_sign ^ b_sign,
        )?;
        Ok(self)
    }

    pub fn sub_product(mut self, a_bits: u32, b_bits: u32) -> Result<Self, FixedError> {
        let (a_sign, a_mantissa, a_shift) = Self::decode(a_bits)?;
        let (b_sign, b_mantissa, b_shift) = Self::decode(b_bits)?;
        self.apply_signed_product(
            (a_mantissa as u64) * (b_mantissa as u64),
            a_shift + b_shift,
            !(a_sign ^ b_sign),
        )?;
        Ok(self)
    }

    pub fn recompute(q: &[u32], x: &[u32]) -> Result<Self, FixedError> {
        if q.len() != x.len() {
            return Err(FixedError::DimensionMismatch);
        }
        let mut positive = [0u64; WORDS];
        let mut negative = [0u64; WORDS];
        for (&q_bits, &x_bits) in q.iter().zip(x) {
            let (q_sign, q_mantissa, q_shift) = Self::decode(q_bits)?;
            let (x_sign, x_mantissa, x_shift) = Self::decode(x_bits)?;
            let product = (q_mantissa as u64) * (x_mantissa as u64);
            let target = if q_sign ^ x_sign { &mut negative } else { &mut positive };
            Self::add_unsigned_product(target, product, q_shift + x_shift)?;
        }
        match Self::cmp_unsigned_words(&positive, &negative) {
            core::cmp::Ordering::Equal => Ok(Self::zero()),
            core::cmp::Ordering::Greater => {
                let magnitude = Self::subtract_unsigned_words(&positive, &negative);
                if !Self::magnitude_is_signed_representable(&magnitude, false) {
                    return Err(FixedError::WidthOverflow);
                }
                Ok(Self { limbs: magnitude })
            }
            core::cmp::Ordering::Less => {
                let magnitude = Self::subtract_unsigned_words(&negative, &positive);
                if !Self::magnitude_is_signed_representable(&magnitude, true) {
                    return Err(FixedError::WidthOverflow);
                }
                Ok(Self { limbs: magnitude }.twos_complement())
            }
        }
    }

    /// Compute two endpoint scores in one cache-linear traversal.
    pub fn recompute_pair(
        q_before: &[u32], x_before: &[u32], q_after: &[u32], x_after: &[u32],
    ) -> Result<(Self, Self), FixedError> {
        if q_before.len() != x_before.len()
            || q_before.len() != q_after.len()
            || x_before.len() != x_after.len()
        {
            return Err(FixedError::DimensionMismatch);
        }
        let mut before = Self::zero();
        let mut after = Self::zero();
        for (((&qb, &xb), &qa), &xa) in q_before.iter().zip(x_before).zip(q_after).zip(x_after) {
            before = before.add_product(qb, xb)?;
            after = after.add_product(qa, xa)?;
        }
        Ok((before, after))
    }

    pub fn round_to_f32_bits(&self) -> u32 {
        let negative = self.is_negative();
        let mag = self.unsigned_magnitude();
        let mut top = 0usize;
        for i in (0..WORDS).rev() {
            if mag[i] != 0 {
                top = i * 64 + (63 - mag[i].leading_zeros() as usize);
                break;
            }
        }
        if mag.iter().all(|&word| word == 0) {
            return 0;
        }
        let (exp_field, significand) = if top < 172 {
            let rounded = round_shift_to_u32(&mag, 149);
            if rounded >= 0x0080_0000 {
                (1u32, 0x0080_0000u32)
            } else {
                let sign = if negative { 0x8000_0000 } else { 0 };
                return sign | rounded;
            }
        } else {
            let mut sig = round_shift_to_u32(&mag, top - 23);
            let mut exp = (top - 171) as u32;
            if sig >= 0x0100_0000 {
                sig >>= 1;
                exp += 1;
            }
            (exp, sig)
        };
        let sign = if negative { 0x8000_0000 } else { 0 };
        if exp_field >= 255 {
            return sign | 0x7f80_0000;
        }
        sign | (exp_field << 23) | (significand & 0x007f_ffff)
    }

    pub fn to_hex(&self) -> String {
        let mut out = String::with_capacity(WORDS * 16);
        for limb in self.limbs.iter().rev() {
            use fmt::Write;
            let _ = write!(&mut out, "{limb:016x}");
        }
        out
    }

    pub fn magnitude_hex(&self) -> String {
        let mag = self.unsigned_magnitude();
        let mut out = String::with_capacity(WORDS * 16);
        for limb in mag.iter().rev() {
            use fmt::Write;
            let _ = write!(&mut out, "{limb:016x}");
        }
        out
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum RoundingGuard {
    Certified,
    InsufficientMargin,
    OverflowPossible,
    InvalidMargin,
}

pub fn strict_rn32_order_guard<const WORDS: usize>(
    margin: &Fixed<WORDS>, magnitude: &Fixed<WORDS>,
) -> RoundingGuard {
    if margin.is_negative() || margin.is_zero() {
        return RoundingGuard::InvalidMargin;
    }
    let Ok(overflow) = Fixed::<WORDS>::rn32_overflow_midpoint() else {
        return RoundingGuard::OverflowPossible;
    };
    if magnitude.is_negative() || magnitude.cmp_signed(&overflow) != core::cmp::Ordering::Less {
        return RoundingGuard::OverflowPossible;
    }
    let Ok(error) = magnitude.rn32_error_bound() else {
        return RoundingGuard::InsufficientMargin;
    };
    let Ok(two_error) = error.add(error) else {
        return RoundingGuard::InsufficientMargin;
    };
    if margin.cmp_signed(&two_error) == core::cmp::Ordering::Greater {
        RoundingGuard::Certified
    } else {
        RoundingGuard::InsufficientMargin
    }
}

fn bit_at<const WORDS: usize>(mag: &[u64; WORDS], bit: usize) -> bool {
    let word = bit / 64;
    word < WORDS && ((mag[word] >> (bit % 64)) & 1) != 0
}

fn any_below<const WORDS: usize>(mag: &[u64; WORDS], exclusive: usize) -> bool {
    let full = exclusive / 64;
    if mag.iter().take(full.min(WORDS)).any(|&word| word != 0) {
        return true;
    }
    let rem = exclusive % 64;
    if rem == 0 || full >= WORDS {
        return false;
    }
    (mag[full] & ((1u64 << rem) - 1)) != 0
}

fn round_shift_to_u32<const WORDS: usize>(mag: &[u64; WORDS], shift: usize) -> u32 {
    let word = shift / 64;
    let offset = shift % 64;
    let low = if word < WORDS { mag[word] >> offset } else { 0 };
    let high = if offset != 0 && word + 1 < WORDS {
        mag[word + 1] << (64 - offset)
    } else {
        0
    };
    let quotient = (low | high) as u32;
    if shift == 0 || !bit_at(mag, shift - 1) {
        return quotient;
    }
    let sticky = any_below(mag, shift - 1);
    if sticky || (quotient & 1) != 0 {
        quotient.wrapping_add(1)
    } else {
        quotient
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Edit {
    pub index: usize,
    pub bits: u32,
}

fn validate_edits(edits: &[Edit], len: usize) -> Result<(), FixedError> {
    let mut previous = None;
    for edit in edits {
        if edit.index >= len {
            return Err(FixedError::InvalidEdit);
        }
        if let Some(prior) = previous {
            if edit.index == prior {
                return Err(FixedError::DuplicateEdit);
            }
            if edit.index < prior {
                return Err(FixedError::UnsortedEdit);
            }
        }
        let _ = Fixed::<9>::decode(edit.bits)?;
        previous = Some(edit.index);
    }
    Ok(())
}

/// Apply sparse edits to an exact score without copying or mutating endpoint vectors.
pub fn apply_sparse_score_only<const WORDS: usize>(
    q: &[u32], x: &[u32], q_edits: &[Edit], x_edits: &[Edit], score: Fixed<WORDS>,
) -> Result<(Fixed<WORDS>, usize), FixedError> {
    if q.len() != x.len() {
        return Err(FixedError::DimensionMismatch);
    }
    validate_edits(q_edits, q.len())?;
    validate_edits(x_edits, x.len())?;
    let mut qi = 0usize;
    let mut xi = 0usize;
    let mut next = score;
    let mut touched = 0usize;
    while qi < q_edits.len() || xi < x_edits.len() {
        let q_index = q_edits.get(qi).map(|edit| edit.index);
        let x_index = x_edits.get(xi).map(|edit| edit.index);
        let index = match (q_index, x_index) {
            (Some(a), Some(b)) => a.min(b),
            (Some(a), None) => a,
            (None, Some(b)) => b,
            (None, None) => break,
        };
        let old_q = q[index];
        let old_x = x[index];
        let new_q = if q_index == Some(index) {
            let bits = q_edits[qi].bits;
            qi += 1;
            bits
        } else {
            old_q
        };
        let new_x = if x_index == Some(index) {
            let bits = x_edits[xi].bits;
            xi += 1;
            bits
        } else {
            old_x
        };
        next = next.add_product(new_q, new_x)?.sub_product(old_q, old_x)?;
        touched += 1;
    }
    Ok((next, touched))
}

pub fn apply_sparse<const WORDS: usize>(
    q: &mut [u32], x: &mut [u32], q_edits: &[Edit], x_edits: &[Edit], score: &mut Fixed<WORDS>,
) -> Result<usize, FixedError> {
    let (next, touched) = apply_sparse_score_only(q, x, q_edits, x_edits, *score)?;
    for edit in q_edits {
        q[edit.index] = edit.bits;
    }
    for edit in x_edits {
        x[edit.index] = edit.bits;
    }
    *score = next;
    Ok(touched)
}

#[cfg(test)]
impl Fixed<10> {
    pub fn truncate_576_for_test(self) -> Fixed<9> {
        let mut limbs = [0u64; 9];
        limbs.copy_from_slice(&self.limbs[..9]);
        Fixed { limbs }
    }
}
