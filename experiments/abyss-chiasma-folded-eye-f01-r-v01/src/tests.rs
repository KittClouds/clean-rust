use crate::fixed::{apply_sparse, strict_rn32_order_guard, Edit, Fixed, FixedError, RoundingGuard};

const ONE:u32=0x3f80_0000;
const MAX:u32=0x7f7f_ffff;
const MIN_SUB:u32=1;

#[test]
fn exact_one_and_ieee_rounding_edges() {
    let one=Fixed::<18>::recompute(&[ONE],&[ONE]).unwrap();
    assert_eq!(one.round_to_f32_bits(),ONE);
    assert_eq!(Fixed::<18>::recompute(&[MIN_SUB],&[ONE]).unwrap().round_to_f32_bits(),MIN_SUB);
    assert_eq!(Fixed::<18>::product(MIN_SUB,MIN_SUB).unwrap().round_to_f32_bits(),0);
    assert_eq!(Fixed::<18>::product(MIN_SUB|0x8000_0000,MIN_SUB).unwrap().round_to_f32_bits(),0x8000_0000);
}

#[test]
fn width_candidates_match_and_keep_overflowing_score_exact() {
    let a=Fixed::<18>::recompute(&[MAX;768],&[MAX;768]).unwrap();
    let b=Fixed::<20>::recompute(&[MAX;768],&[MAX;768]).unwrap();
    assert_eq!(a.round_to_f32_bits(),0x7f80_0000);
    assert_eq!(b.round_to_f32_bits(),0x7f80_0000);
    assert_eq!(a.magnitude_hex(),b.magnitude_hex()[16..]);
    assert_eq!(a.sub(a).unwrap().round_to_f32_bits(),0);
}

#[test]
fn transient_spike_replacement_returns_exact_one() {
    let mut q=vec![ONE];
    let mut x=vec![0x60ad_78ec];
    let mut score=Fixed::<18>::recompute(&q,&x).unwrap();
    let expected=Fixed::<18>::recompute(&q,&[ONE]).unwrap();
    apply_sparse(&mut q,&mut x,&[],&[Edit{index:0,bits:ONE}],&mut score).unwrap();
    assert_eq!(score,expected);
    assert_eq!(score.round_to_f32_bits(),ONE);
}

#[test]
fn simultaneous_query_and_item_edits_match_full_reference() {
    let mut q=vec![ONE,0x4000_0000,0xc040_0000];
    let mut x=vec![0x4040_0000,0x3f00_0000,0x3e80_0000];
    let mut score=Fixed::<18>::recompute(&q,&x).unwrap();
    let qe=[Edit{index:0,bits:0x3f00_0000},Edit{index:2,bits:0x4080_0000}];
    let xe=[Edit{index:0,bits:0x4000_0000},Edit{index:1,bits:0xbf80_0000}];
    apply_sparse(&mut q,&mut x,&qe,&xe,&mut score).unwrap();
    assert_eq!(score,Fixed::<18>::recompute(&q,&x).unwrap());
    assert_eq!(score,Fixed::<20>::recompute(&q,&x).unwrap().truncate_576_for_test());
}

#[test]
fn invalid_edits_refuse_without_partial_commit() {
    let mut q=vec![ONE,ONE]; let mut x=vec![ONE,ONE];
    let mut score=Fixed::<18>::recompute(&q,&x).unwrap();
    let old_score=score; let old_q=q.clone(); let old_x=x.clone();
    let duplicate=[Edit{index:0,bits:0},Edit{index:0,bits:ONE}];
    assert_eq!(apply_sparse(&mut q,&mut x,&duplicate,&[],&mut score),Err(FixedError::DuplicateEdit));
    assert_eq!(q,old_q); assert_eq!(x,old_x); assert_eq!(score,old_score);
    let nonfinite=[Edit{index:1,bits:0x7f80_0000}];
    assert_eq!(apply_sparse(&mut q,&mut x,&nonfinite,&[],&mut score),Err(FixedError::NonFiniteInput));
    assert_eq!(q,old_q); assert_eq!(score,old_score);
}

#[test]
fn field_rounding_guard_is_strict_and_fails_closed() {
    use RoundingGuard::*;
    let err = Fixed::<18>::pow2(401).unwrap();
    let two_err = err.add(err).unwrap();
    let one_more = two_err.add(Fixed::<18>::pow2(0).unwrap()).unwrap();
    let near_finite = Fixed::<18>::rn32_overflow_midpoint().unwrap().sub(Fixed::<18>::pow2(0).unwrap()).unwrap();
    assert_eq!(strict_rn32_order_guard(&one_more, &near_finite), Certified);
    assert_eq!(strict_rn32_order_guard(&two_err, &near_finite), InsufficientMargin);
    assert_eq!(strict_rn32_order_guard(&Fixed::<18>::zero(), &near_finite), InvalidMargin);
    assert_eq!(strict_rn32_order_guard(&one_more, &Fixed::<18>::rn32_overflow_midpoint().unwrap()), OverflowPossible);
}

#[test]
fn field_rounding_guard_covers_subnormal_and_binade_edges() {
    use RoundingGuard::*;
    let subnormal_twice_error = Fixed::<18>::pow2(149).unwrap();
    let subnormal_margin = subnormal_twice_error.add(Fixed::<18>::pow2(0).unwrap()).unwrap();
    assert_eq!(strict_rn32_order_guard(&subnormal_margin, &Fixed::<18>::pow2(148).unwrap()), Certified);
    assert_eq!(strict_rn32_order_guard(&subnormal_twice_error, &Fixed::<18>::pow2(148).unwrap()), InsufficientMargin);
    for top in [171usize, 172, 173, 200, 300, 425] {
        let magnitude = Fixed::<18>::pow2(top).unwrap();
        let err = magnitude.rn32_error_bound().unwrap();
        let margin = err.add(err).unwrap().add(Fixed::<18>::pow2(0).unwrap()).unwrap();
        assert_eq!(strict_rn32_order_guard(&margin, &magnitude), Certified, "top bit {top}");
    }
}

#[test]
fn signed_fixed_comparison_orders_negative_values_correctly() {
    use core::cmp::Ordering::*;
    let minus_two = Fixed::<1>::from_raw_for_test([0xffff_fffe]);
    let minus_one = Fixed::<1>::from_raw_for_test([0xffff_ffff]);
    let zero = Fixed::<1>::zero();
    let one = Fixed::<1>::from_raw_for_test([1]);
    assert_eq!(minus_two.cmp_signed(&minus_one), Less);
    assert_eq!(minus_one.cmp_signed(&zero), Less);
    assert_eq!(zero.cmp_signed(&one), Less);
}

#[test]
fn carry_and_borrow_cross_every_limb_boundary() {
    for boundary in (32..576).step_by(32) {
        let one_below = Fixed::<18>::pow2(boundary - 1).unwrap();
        let at_boundary = Fixed::<18>::pow2(boundary).unwrap();
        assert_eq!(one_below.add(one_below).unwrap(), at_boundary);
        let all_lower_bits = at_boundary.sub(Fixed::<18>::pow2(0).unwrap()).unwrap();
        assert_eq!(all_lower_bits.add(Fixed::<18>::pow2(0).unwrap()).unwrap(), at_boundary);
    }
    for boundary in (32..640).step_by(32) {
        let one_below = Fixed::<20>::pow2(boundary - 1).unwrap();
        let at_boundary = Fixed::<20>::pow2(boundary).unwrap();
        assert_eq!(one_below.add(one_below).unwrap(), at_boundary);
        let all_lower_bits = at_boundary.sub(Fixed::<20>::pow2(0).unwrap()).unwrap();
        assert_eq!(all_lower_bits.add(Fixed::<20>::pow2(0).unwrap()).unwrap(), at_boundary);
    }
}

#[test]
fn long_alternating_maximum_products_cancel_exactly() {
    let max = 0x7f7f_ffff;
    let one = 0x3f80_0000;
    let mut a = Fixed::<18>::zero();
    let mut b = Fixed::<20>::zero();
    for _ in 0..10_000 {
        a = a.add_product(max, one).unwrap().sub_product(max, one).unwrap();
        b = b.add_product(max, one).unwrap().sub_product(max, one).unwrap();
    }
    assert!(a.is_zero());
    assert!(b.is_zero());
}

#[test]
fn score_width_overflow_is_detected_in_both_candidates() {
    let mut raw576 = [u32::MAX; 18];
    raw576[17] = 0x7fff_ffff;
    let mut raw640 = [u32::MAX; 20];
    raw640[19] = 0x7fff_ffff;
    assert_eq!(Fixed::<18>::from_raw_for_test(raw576).add(Fixed::<18>::pow2(0).unwrap()), Err(FixedError::WidthOverflow));
    assert_eq!(Fixed::<20>::from_raw_for_test(raw640).add(Fixed::<20>::pow2(0).unwrap()), Err(FixedError::WidthOverflow));
}

#[test]
fn signed_overflow_is_detected() {
    let max=Fixed::<1>::from_raw_for_test([0x7fff_ffff]);
    let one=Fixed::<1>::from_raw_for_test([1]);
    assert_eq!(max.add(one),Err(FixedError::WidthOverflow));
}
