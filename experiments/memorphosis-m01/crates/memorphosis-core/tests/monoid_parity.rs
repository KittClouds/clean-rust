use memorphosis_core::{AttentionState, attention_reference_fp64};

fn det_f32(seed: u64, scale: f32) -> f32 {
    // SplitMix64 deterministic PRNG mapped to [-scale, scale]
    let mut x = seed.wrapping_add(0x9E37_79B9_7F4A_7C15);
    x = (x ^ (x >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
    x = (x ^ (x >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
    x ^= x >> 31;
    let u = ((x >> 40) as f32) / 16_777_215.0; // [0, 1]
    (u * 2.0 - 1.0) * scale
}

#[test]
fn monoid_invariants_across_trees_masks_and_extreme_scales() {
    const D: usize = 256;

    // 1. Empty identity laws + fully masked query contract
    let e = AttentionState::<D>::empty();
    let mut s1 = AttentionState::<D>::empty();
    let v_one = [0.25f32; D];
    s1.accumulate(1.5, &v_one).unwrap();
    assert_eq!(e.merge(&s1).unwrap(), s1);
    assert_eq!(s1.merge(&e).unwrap(), s1);
    assert_eq!(e.merge(&e).unwrap(), e);
    assert_eq!(e.finalize().unwrap(), None);
    assert_eq!(e.finalize_gated(&[1.0f32; D]).unwrap(), [0.0f32; D]);

    // 2. Non-finite rejection
    let mut bad = AttentionState::<D>::empty();
    assert!(bad.accumulate(f32::NAN, &v_one).is_err());
    assert!(bad.accumulate(f32::INFINITY, &v_one).is_err());
    let mut bad_v = v_one;
    bad_v[17] = f32::NAN;
    assert!(bad.accumulate(0.5, &bad_v).is_err());

    // 3. Multi-length, multi-partition, shuffled tree vs FP64 reference
    let lengths = [1usize, 7, 17, 63, 64, 127, 128, 129, 255, 513, 1025, 3584];
    let scales = [1.0f32, 20.0f32, 100.0f32];
    let mut max_fp32_err = 0.0f64;

    for (li, &len) in lengths.iter().enumerate() {
        for (si, &scale) in scales.iter().enumerate() {
            let mut scores = Vec::with_capacity(len);
            let mut values = Vec::with_capacity(len);
            let mut mask = Vec::with_capacity(len);
            for t in 0..len {
                let base = ((li * 10000 + si * 4000 + t) as u64) + 1;
                // Include repeated equal scores periodically & extreme offsets
                let s = if t % 19 == 0 {
                    scale * 0.75
                } else {
                    det_f32(base * 3, scale) + (if si == 2 { 500.0 } else { 0.0 })
                };
                scores.push(s);
                let val: [f32; D] = std::array::from_fn(|d| det_f32(base * 257 + d as u64, 2.0));
                values.push(val);
                // Keep at least index 0 unmasked in all-nonempty cases; mask every 5th except when testing len==1
                mask.push(len == 1 || (t % 5 != 2));
            }

            let ref64 = attention_reference_fp64(&scores, &values, &mask)
                .unwrap()
                .expect("non-empty reference");

            // Partition with uneven boundaries + injected empty partitions!
            let p_splits = [1usize, 3, 8, 28];
            for &p_cnt in &p_splits {
                let chunk = len.div_ceil(p_cnt).max(1);
                let mut parts = Vec::new();
                parts.push(AttentionState::<D>::empty()); // Leading empty identity!
                for start in (0..len).step_by(chunk) {
                    let end = (start + chunk).min(len);
                    parts.push(
                        AttentionState::accumulate_masked_slice(
                            &scores[start..end],
                            &values[start..end],
                            &mask[start..end],
                        )
                        .unwrap(),
                    );
                    if start % 2 == 0 {
                        parts.push(AttentionState::<D>::empty()); // Mid empty identity!
                    }
                }
                parts.push(AttentionState::<D>::empty()); // Trailing empty identity!

                // Compare sequential, balanced, and reversed-shuffled reduction trees!
                let seq_out = AttentionState::reduce_sequential(&parts)
                    .unwrap()
                    .finalize()
                    .unwrap()
                    .unwrap();
                let bal_out = AttentionState::reduce_balanced(&parts)
                    .unwrap()
                    .finalize()
                    .unwrap()
                    .unwrap();
                let mut rev_parts = parts.clone();
                rev_parts.reverse();
                let rev_out = AttentionState::reduce_balanced(&rev_parts)
                    .unwrap()
                    .finalize()
                    .unwrap()
                    .unwrap();

                for d in 0..D {
                    let e_seq = ((seq_out[d] as f64) - ref64[d]).abs();
                    let e_bal = ((bal_out[d] as f64) - ref64[d]).abs();
                    let e_rev = ((rev_out[d] as f64) - ref64[d]).abs();
                    max_fp32_err = max_fp32_err.max(e_seq).max(e_bal).max(e_rev);
                    assert!(e_seq < 5e-5, "seq err len={len} scale={scale} d={d}: {e_seq}");
                    assert!(e_bal < 5e-5, "bal err len={len} scale={scale} d={d}: {e_bal}");
                    assert!(e_rev < 5e-5, "rev err len={len} scale={scale} d={d}: {e_rev}");
                }
            }
        }
    }
    println!("monoid_invariants passed all 36 (length x scale) x 4 partition splits! max_fp32_err={max_fp32_err:.3e}");
}
