use wide::u64x4;

/// Tests whether equally sized packed signatures intersect. The four-word
/// kernel is SIMD; the short tail stays scalar and exact.
#[inline]
pub fn any_and(left: &[u64], right: &[u64]) -> bool {
    assert_eq!(left.len(), right.len());
    let vector_end = left.len() & !3;
    for i in (0..vector_end).step_by(4) {
        let a = u64x4::from([left[i], left[i + 1], left[i + 2], left[i + 3]]);
        let b = u64x4::from([right[i], right[i + 1], right[i + 2], right[i + 3]]);
        let lanes = (a & b).to_array();
        if (lanes[0] | lanes[1] | lanes[2] | lanes[3]) != 0 {
            return true;
        }
    }
    left[vector_end..]
        .iter()
        .zip(&right[vector_end..])
        .any(|(&a, &b)| a & b != 0)
}

/// In-place packed union used by reverse-topological residual propagation.
#[inline]
pub fn or_assign(dst: &mut [u64], src: &[u64]) {
    assert_eq!(dst.len(), src.len());
    let vector_end = dst.len() & !3;
    for i in (0..vector_end).step_by(4) {
        let a = u64x4::from([dst[i], dst[i + 1], dst[i + 2], dst[i + 3]]);
        let b = u64x4::from([src[i], src[i + 1], src[i + 2], src[i + 3]]);
        let lanes = (a | b).to_array();
        dst[i..i + 4].copy_from_slice(&lanes);
    }
    for (d, s) in dst[vector_end..].iter_mut().zip(&src[vector_end..]) {
        *d |= *s;
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn vector_intersection_matches_scalar_for_all_tails() {
        for len in 0..20 {
            let a: Vec<u64> = (0..len).map(|i| (i as u64).wrapping_mul(17)).collect();
            let mut b: Vec<u64> = (0..len).map(|i| (i as u64).wrapping_mul(31)).collect();
            if len > 0 && len % 3 == 0 {
                b[len - 1] = a[len - 1];
            }
            let scalar = a.iter().zip(&b).any(|(&x, &y)| x & y != 0);
            assert_eq!(any_and(&a, &b), scalar, "length {len}");
            let mut got = a.clone();
            or_assign(&mut got, &b);
            let expected: Vec<_> = a.iter().zip(&b).map(|(&x, &y)| x | y).collect();
            assert_eq!(got, expected, "length {len}");
        }
    }
}
