use core::fmt;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum FixedError {
    NonFiniteInput, WidthOverflow, DimensionMismatch, InvalidEdit, DuplicateEdit, UnsortedEdit,
}
impl fmt::Display for FixedError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result { write!(f, "{:?}", self) }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Fixed<const N: usize> { limbs: [u32; N] }

impl<const N: usize> Fixed<N> {
    pub const fn zero() -> Self { Self { limbs: [0; N] } }

    #[cfg(test)]
    pub fn from_raw_for_test(limbs: [u32; N]) -> Self { Self { limbs } }

    pub fn is_negative(&self) -> bool {
        N > 0 && (self.limbs[N - 1] & 0x8000_0000) != 0
    }

    pub fn is_zero(&self) -> bool { self.limbs.iter().all(|&x| x == 0) }

    pub fn cmp_signed(&self, rhs: &Self) -> core::cmp::Ordering {
        use core::cmp::Ordering;
        let an = self.is_negative();
        let bn = rhs.is_negative();
        if an != bn { return if an { Ordering::Less } else { Ordering::Greater }; }
        let mut i = N;
        while i > 0 {
            i -= 1;
            match self.limbs[i].cmp(&rhs.limbs[i]) {
                Ordering::Equal => {},
                non_equal => return non_equal,
            }
        }
        Ordering::Equal
    }

    pub fn pow2(bit: usize) -> Result<Self, FixedError> {
        if bit >= N * 32 { return Err(FixedError::WidthOverflow); }
        let mut limbs = [0u32; N];
        limbs[bit / 32] = 1u32 << (bit % 32);
        let value = Self { limbs };
        if value.is_negative() { Err(FixedError::WidthOverflow) } else { Ok(value) }
    }

    /// Conservative RN32 error in product-grid units (2^-298), for every
    /// exact value whose absolute magnitude is at most `self`.
    pub fn rn32_error_bound(&self) -> Result<Self, FixedError> {
        let mag = self.unsigned_magnitude();
        let mut top = None;
        for i in (0..N).rev() {
            if mag[i] != 0 {
                top = Some(i * 32 + (31 - mag[i].leading_zeros() as usize));
                break;
            }
        }
        // Half of one subnormal ULP, expressed in 2^-298 units.
        let bit = top.map_or(148, |h| 148.max(h.saturating_sub(24)));
        Self::pow2(bit)
    }

    /// Exact RN32 overflow midpoint on the 2^-298 score grid: 2^128 - 2^103.
    pub fn rn32_overflow_midpoint() -> Result<Self, FixedError> {
        Self::pow2(426)?.sub(Self::pow2(401)?)
    }

    pub fn add(self, rhs: Self) -> Result<Self, FixedError> {
        let a_negative = self.is_negative();
        let b_negative = rhs.is_negative();
        let mut out = [0u32; N];
        let mut carry = 0u64;
        for i in 0..N {
            let sum = self.limbs[i] as u64 + rhs.limbs[i] as u64 + carry;
            out[i] = sum as u32;
            carry = sum >> 32;
        }
        let out_negative = N > 0 && (out[N - 1] & 0x8000_0000) != 0;
        if a_negative == b_negative && out_negative != a_negative {
            return Err(FixedError::WidthOverflow);
        }
        Ok(Self { limbs: out })
    }

    pub fn sub(self, rhs: Self) -> Result<Self, FixedError> {
        self.add(rhs.twos_complement())
    }

    fn twos_complement(self) -> Self {
        let mut out = self.limbs;
        let mut carry = 1u64;
        for limb in &mut out {
            let value = (!*limb) as u64 + carry;
            *limb = value as u32;
            carry = value >> 32;
        }
        Self { limbs: out }
    }

    fn unsigned_magnitude(&self) -> [u32; N] {
        if self.is_negative() { self.twos_complement().limbs } else { self.limbs }
    }

    fn decode(bits: u32) -> Result<(bool, u32, usize), FixedError> {
        let exponent = ((bits >> 23) & 0xff) as usize;
        let fraction = bits & 0x007f_ffff;
        if exponent == 0xff { return Err(FixedError::NonFiniteInput); }
        if exponent == 0 { Ok(((bits >> 31) != 0, fraction, 0)) }
        else { Ok(((bits >> 31) != 0, 0x0080_0000 | fraction, exponent - 1)) }
    }

    pub fn product(a_bits: u32, b_bits: u32) -> Result<Self, FixedError> {
        if N < 18 { return Err(FixedError::WidthOverflow); }
        let (a_sign, a_mantissa, a_shift) = Self::decode(a_bits)?;
        let (b_sign, b_mantissa, b_shift) = Self::decode(b_bits)?;
        let product = (a_mantissa as u64) * (b_mantissa as u64);
        let mut out = [0u32; N];
        if product != 0 {
            let shift = a_shift + b_shift;
            let word = shift / 32;
            let bit = shift % 32;
            let shifted = (product as u128) << bit;
            let mut carry = 0u64;
            for part in 0..3 {
                let pos = word + part;
                let piece = (shifted >> (32 * part)) as u32;
                if pos >= N {
                    if piece != 0 || carry != 0 { return Err(FixedError::WidthOverflow); }
                    continue;
                }
                let sum = out[pos] as u64 + piece as u64 + carry;
                out[pos] = sum as u32;
                carry = sum >> 32;
            }
            let mut pos = word + 3;
            while carry != 0 {
                if pos >= N { return Err(FixedError::WidthOverflow); }
                let sum = out[pos] as u64 + carry;
                out[pos] = sum as u32;
                carry = sum >> 32;
                pos += 1;
            }
        }
        let mut value = Self { limbs: out };
        if product != 0 && (a_sign ^ b_sign) { value = value.twos_complement(); }
        Ok(value)
    }

    pub fn add_product(self, a_bits: u32, b_bits: u32) -> Result<Self, FixedError> {
        self.add(Self::product(a_bits, b_bits)?)
    }

    pub fn sub_product(self, a_bits: u32, b_bits: u32) -> Result<Self, FixedError> {
        self.sub(Self::product(a_bits, b_bits)?)
    }

    pub fn recompute(q: &[u32], x: &[u32]) -> Result<Self, FixedError> {
        if q.len() != x.len() { return Err(FixedError::DimensionMismatch); }
        let mut acc = Self::zero();
        for (&qb, &xb) in q.iter().zip(x) { acc = acc.add_product(qb, xb)?; }
        Ok(acc)
    }

    pub fn round_to_f32_bits(&self) -> u32 {
        let negative = self.is_negative();
        let mag = self.unsigned_magnitude();
        let mut top = 0usize;
        for i in (0..N).rev() {
            if mag[i] != 0 {
                top = i * 32 + (31 - mag[i].leading_zeros() as usize);
                break;
            }
        }
        if mag.iter().all(|&x| x == 0) { return 0; }
        let (exp_field, significand) = if top < 172 {
            let rounded = round_shift_to_u32(&mag, 149);
            if rounded >= 0x0080_0000 { (1u32, 0x0080_0000u32) }
            else {
                let sign = if negative { 0x8000_0000 } else { 0 };
                return sign | rounded;
            }
        } else {
            let mut sig = round_shift_to_u32(&mag, top - 23);
            let mut exp = (top - 171) as u32;
            if sig >= 0x0100_0000 { sig >>= 1; exp += 1; }
            (exp, sig)
        };
        let sign = if negative { 0x8000_0000 } else { 0 };
        if exp_field >= 255 { return sign | 0x7f80_0000; }
        sign | (exp_field << 23) | (significand & 0x007f_ffff)
    }

    pub fn to_hex(&self) -> String {
        let mut out = String::with_capacity(N * 8);
        for limb in self.limbs.iter().rev() {
            use fmt::Write;
            let _ = write!(&mut out, "{:08x}", limb);
        }
        out
    }

    pub fn magnitude_hex(&self) -> String {
        let mag = self.unsigned_magnitude();
        let mut out = String::with_capacity(N * 8);
        for limb in mag.iter().rev() {
            use fmt::Write;
            let _ = write!(&mut out, "{:08x}", limb);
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

/// Certify strict RN32 order for two exact scores when `margin` is a proven
/// positive lower bound on their real-score separation and `magnitude` bounds
/// both absolute scores. All values use the common 2^-298 exact grid.
pub fn strict_rn32_order_guard<const N: usize>(
    margin: &Fixed<N>, magnitude: &Fixed<N>,
) -> RoundingGuard {
    if margin.is_negative() || margin.is_zero() { return RoundingGuard::InvalidMargin; }
    let Ok(overflow) = Fixed::<N>::rn32_overflow_midpoint() else { return RoundingGuard::OverflowPossible; };
    if magnitude.is_negative() || magnitude.cmp_signed(&overflow) != core::cmp::Ordering::Less {
        return RoundingGuard::OverflowPossible;
    }
    let Ok(error) = magnitude.rn32_error_bound() else { return RoundingGuard::InsufficientMargin; };
    let Ok(two_error) = error.add(error) else { return RoundingGuard::InsufficientMargin; };
    if margin.cmp_signed(&two_error) == core::cmp::Ordering::Greater {
        RoundingGuard::Certified
    } else {
        RoundingGuard::InsufficientMargin
    }
}

fn bit_at<const N: usize>(mag: &[u32; N], bit: usize) -> bool {
    let word = bit / 32;
    word < N && ((mag[word] >> (bit % 32)) & 1) != 0
}
fn any_below<const N: usize>(mag: &[u32; N], exclusive: usize) -> bool {
    let full = exclusive / 32;
    if mag.iter().take(full.min(N)).any(|&w| w != 0) { return true; }
    let rem = exclusive % 32;
    if rem == 0 || full >= N { return false; }
    (mag[full] & ((1u32 << rem) - 1)) != 0
}
fn round_shift_to_u32<const N: usize>(mag: &[u32; N], shift: usize) -> u32 {
    let mut quotient = 0u32;
    for bit in 0..32 { if bit_at(mag, shift + bit) { quotient |= 1u32 << bit; } }
    if shift == 0 || !bit_at(mag, shift - 1) { return quotient; }
    let sticky = any_below(mag, shift - 1);
    if sticky || (quotient & 1) != 0 { quotient.wrapping_add(1) } else { quotient }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Edit { pub index: usize, pub bits: u32 }

fn validate_edits(edits: &[Edit], len: usize) -> Result<(), FixedError> {
    let mut previous = None;
    for e in edits {
        if e.index >= len { return Err(FixedError::InvalidEdit); }
        if let Some(p) = previous {
            if e.index == p { return Err(FixedError::DuplicateEdit); }
            if e.index < p { return Err(FixedError::UnsortedEdit); }
        }
        let _ = Fixed::<18>::decode(e.bits)?;
        previous = Some(e.index);
    }
    Ok(())
}

pub fn apply_sparse<const N: usize>(
    q: &mut [u32], x: &mut [u32], q_edits: &[Edit], x_edits: &[Edit], acc: &mut Fixed<N>,
) -> Result<usize, FixedError> {
    if q.len() != x.len() { return Err(FixedError::DimensionMismatch); }
    validate_edits(q_edits, q.len())?;
    validate_edits(x_edits, x.len())?;
    let mut qi = 0usize;
    let mut xi = 0usize;
    let mut staged = *acc;
    let mut touched = 0usize;
    while qi < q_edits.len() || xi < x_edits.len() {
        let q_index = q_edits.get(qi).map(|e| e.index);
        let x_index = x_edits.get(xi).map(|e| e.index);
        let index = match (q_index, x_index) {
            (Some(a), Some(b)) => a.min(b), (Some(a), None) => a,
            (None, Some(b)) => b, (None, None) => break,
        };
        let old_q = q[index];
        let old_x = x[index];
        let new_q = if q_index == Some(index) { let v=q_edits[qi].bits; qi+=1; v } else { old_q };
        let new_x = if x_index == Some(index) { let v=x_edits[xi].bits; xi+=1; v } else { old_x };
        staged = staged.add_product(new_q, new_x)?.sub_product(old_q, old_x)?;
        touched += 1;
    }
    for e in q_edits { q[e.index] = e.bits; }
    for e in x_edits { x[e.index] = e.bits; }
    *acc = staged;
    Ok(touched)
}

#[cfg(test)]
impl Fixed<20> {
    pub fn truncate_576_for_test(self) -> Fixed<18> {
        let mut limbs=[0u32;18];
        limbs.copy_from_slice(&self.limbs[..18]);
        Fixed { limbs }
    }
}
