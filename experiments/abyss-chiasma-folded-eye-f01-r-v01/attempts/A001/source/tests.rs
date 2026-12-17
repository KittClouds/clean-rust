use crate::fixed::{apply_sparse, Edit, Fixed, FixedError};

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
fn signed_overflow_is_detected() {
    let max=Fixed::<1>::from_raw_for_test([0x7fff_ffff]);
    let one=Fixed::<1>::from_raw_for_test([1]);
    assert_eq!(max.add(one),Err(FixedError::WidthOverflow));
}
