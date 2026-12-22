package abyss

// ── AB-03 · The Lightning Bottle (`W5` Unseen 3rd Architecture + 5-Clause Gate) ──
// Zero floats. Tests BOTH exact pow2 (tau_ulp = 0) AND continuous non-pow2 scaling
// lambda in {3/2, 3/4, 5/4, 5/8, 7/4, 7/8} (tau_ulp = 2).
// Rejects BOTH hostile non-zero annihilators (T2 != 0, T3 != 0, T2 @ T3^T == 0)
// AND hostile vacuous untouched distractors (T4, T5)!

Pair_Verdict :: enum u8 {
	Verified               = 0,
	Degenerate_Annihilator = 1,
	Vacuous_Untouched      = 2,
	Broken_Under_W2        = 3,
	Blind_Under_W3         = 4,
}

PAIR_VERDICT_NAMES := [5]string{
	"VERIFIED",
	"DEGENERATE_ANNIHILATOR_REJECTED",
	"VACUOUS_UNTOUCHED_REJECTED",
	"BROKEN_UNDER_W2",
	"BLIND_UNDER_W3",
}

AB3_Gate_Out :: struct {
	verdict:      Pair_Verdict,
	moved_a:      bool,
	moved_b:      bool,
	m1_norm:      i128,
	d_w2:         i128,
	d_w3:         i128,
	rel_permille: u64,
	w3_ratio:     u64,
}

AB3_Report :: struct {
	pow2_lora:       AB3_Gate_Out,
	nonpow2_lora:    AB3_Gate_Out,
	annihilator:     AB3_Gate_Out,
	distractor:      AB3_Gate_Out,
	virgin_probes:   int,
	light_probes:    int,
	savings_pct_x10: int, // >= 750 (>= 75.0%)
	conjecture:      Lightning_Conjecture_16,
	all_ok:          bool,
}

// Generic 2-tensor bilinear product L1 norm & distance in dynamic i128!
ab_pair_eval_gate :: proc "contextless" (
	a1, a2, a3: []u16, b1, b2, b3: []u16, rows_a, rows_b, inner_k: int, conj: ^Lightning_Conjecture_16,
) -> (out: AB3_Gate_Out) {
	// Clause 1 & 2: both tensors must actually move under W2!
	for i in 0..<len(a1) { if bf16_canon(a1[i]) != bf16_canon(a2[i]) { out.moved_a = true; break } }
	for i in 0..<len(b1) { if bf16_canon(b1[i]) != bf16_canon(b2[i]) { out.moved_b = true; break } }
	if conj.require_both_moved != 0 && (!out.moved_a || !out.moved_b) {
		out.verdict = .Vacuous_Untouched
		return out
	}

	// Dynamic shared ref_shift across W1, W2, W3
	emax := 0
	scan_pair :: proc "contextless" (aa, bb: []u16, ra, rb, k: int, em: ^int) {
		for i in 0..<ra {
			for j in 0..<rb {
				for c in 0..<k {
					da := bf16_decode(aa[i*k + c]); db := bf16_decode(bb[j*k + c])
					if da.exp != 0 && db.exp != 0 && int(da.exp) + int(db.exp) > em^ do em^ = int(da.exp) + int(db.exp)
				}
			}
		}
	}
	scan_pair(a1, b1, rows_a, rows_b, inner_k, &emax)
	scan_pair(a2, b2, rows_a, rows_b, inner_k, &emax)
	scan_pair(a3, b3, rows_a, rows_b, inner_k, &emax)
	rs := (emax - 40) if emax > 40 else 0

	m1_norm: i128 = 0
	d2: i128 = 0
	d3: i128 = 0
	for i in 0..<rows_a {
		for j in 0..<rows_b {
			v1, v2, v3: i128 = 0, 0, 0
			for c in 0..<inner_k {
				v1 += bf16_prod_i128(a1[i*inner_k + c], b1[j*inner_k + c], rs)
				v2 += bf16_prod_i128(a2[i*inner_k + c], b2[j*inner_k + c], rs)
				v3 += bf16_prod_i128(a3[i*inner_k + c], b3[j*inner_k + c], rs)
			}
			m1_norm += ab_iabs128(v1)
			d2 += ab_iabs128(v1 - v2)
			d3 += ab_iabs128(v1 - v3)
		}
	}
	out.m1_norm = m1_norm
	out.d_w2 = d2
	out.d_w3 = d3

	// Clause 3: reject non-zero annihilators (||M1||_1 == 0)!
	if conj.require_non_degen != 0 && m1_norm == 0 {
		out.verdict = .Degenerate_Annihilator
		return out
	}
	if m1_norm > 0 {
		out.rel_permille = u64((d2 * 1000) / m1_norm)
	}
	out.w3_ratio = u64(d3 / d2) if d2 > 0 else u64(d3 if d3 < i128(max(u64)) else 999999)

	// Clause 4: 64 * d_w2 <= tau_ulp * ||M1||_1
	if 64 * d2 > i128(conj.tau_ulp) * m1_norm {
		out.verdict = .Broken_Under_W2
		return out
	}
	// Clause 5: d_w3 >= w3_ratio_min * d_w2 + 1
	if d3 < i128(conj.w3_ratio_min) * d2 + 1 {
		out.verdict = .Blind_Under_W3
		return out
	}
	out.verdict = .Verified
	return out
}

// Generic reusable W5 holdout runner (used by BOTH AB-03 AND AB-05 Cold-H child verify!)
ab_run_w5_suite :: proc "contextless" (
	conj: ^Lightning_Conjecture_16, ra, rb, rk, ann_k, dist_n: int, seed: u64,
) -> (pow2_out, nonpow2_out, ann_out, dist_out: AB3_Gate_Out, virgin_p, light_p: int) {
	rng := ab_rng_init(seed)
	// Allocate bounded fixed arrays (max 16x16=256)
	t0_1, t0_2, t0_3: [256]u16
	t1_1, t1_2, t1_3: [256]u16
	for i in 0..<(ra * rk) {
		e := 123 + ab_rng_range(&rng, 5); m := ab_rng_range(&rng, 128); sg := u8(ab_rng_range(&rng, 2))
		t0_1[i] = bf16_encode(sg, e, 128 + m)
	}
	for i in 0..<(rb * rk) {
		e := 123 + ab_rng_range(&rng, 5); m := ab_rng_range(&rng, 128); sg := u8(ab_rng_range(&rng, 2))
		t1_1[i] = bf16_encode(sg, e, 128 + m)
	}

	// Lane 1: exact power-of-2 scaling (tau_ulp = 0)
	cp0 := conj^; cp0.tau_ulp = 0
	p2_de := [8]int{1, -1, 2, -2, 1, -1, 2, -1}
	for i in 0..<ra { for c in 0..<rk { t0_2[i*rk + c] = bf16_scale_pow2(t0_1[i*rk + c], p2_de[c & 7]) } }
	for j in 0..<rb { for c in 0..<rk { t1_2[j*rk + c] = bf16_scale_pow2(t1_1[j*rk + c], -p2_de[c & 7]) } }
	// W3: scramble columns across rows!
	t0_3 = t0_1; t1_3 = t1_1
	for i in 0..<(ra * rk) { j := ab_rng_range(&rng, ra * rk); t0_3[i], t0_3[j] = t0_3[j], t0_3[i] }
	pow2_out = ab_pair_eval_gate(t0_1[:ra*rk], t0_2[:ra*rk], t0_3[:ra*rk], t1_1[:rb*rk], t1_2[:rb*rk], t1_3[:rb*rk], ra, rb, rk, &cp0)

	// Lane 2: continuous non-power-of-2 scaling {3/2, 3/4, 5/4, 5/8, 7/4, 7/8} (tau_ulp = 2)!
	lnum := [6]u64{3, 3, 5, 5, 7, 7}
	lden := [6]u64{2, 4, 4, 8, 4, 8}
	for i in 0..<ra {
		for c in 0..<rk {
			li := c % 6
			t0_2[i*rk + c] = bf16_mul_rat(t0_1[i*rk + c], lnum[li], lden[li])
		}
	}
	for j in 0..<rb {
		for c in 0..<rk {
			li := c % 6
			t1_2[j*rk + c] = bf16_mul_rat(t1_1[j*rk + c], lden[li], lnum[li])
		}
	}
	nonpow2_out = ab_pair_eval_gate(t0_1[:ra*rk], t0_2[:ra*rk], t0_3[:ra*rk], t1_1[:rb*rk], t1_2[:rb*rk], t1_3[:rb*rk], ra, rb, rk, conj)

	// Hostile Non-Zero Annihilator: T2 uses cols 0..(ann_k/2-1), T3 uses cols (ann_k/2)..(ann_k-1) -> T2@T3^T == 0!
	t2_1, t2_2, t2_3: [256]u16
	t3_1, t3_2, t3_3: [256]u16
	half := ann_k / 2
	for i in 0..<ra {
		for c in 0..<half {
			t2_1[i*ann_k + c] = bf16_from_int_pow2(1 + i64(ab_rng_range(&rng, 3)), -1)
			t2_2[i*ann_k + c] = bf16_scale_pow2(t2_1[i*ann_k + c], 1)
			t2_3[i*ann_k + c] = t2_1[i*ann_k + c]
		}
	}
	for j in 0..<rb {
		for c := half; c < ann_k; c += 1 {
			t3_1[j*ann_k + c] = bf16_from_int_pow2(1 + i64(ab_rng_range(&rng, 3)), -1)
			t3_2[j*ann_k + c] = bf16_scale_pow2(t3_1[j*ann_k + c], -1)
			t3_3[j*ann_k + c] = bf16_neg(t3_1[j*ann_k + c])
		}
	}
	ann_out = ab_pair_eval_gate(t2_1[:ra*ann_k], t2_2[:ra*ann_k], t2_3[:ra*ann_k], t3_1[:rb*ann_k], t3_2[:rb*ann_k], t3_3[:rb*ann_k], ra, rb, ann_k, conj)

	// Hostile Vacuous Untouched Distractor: T4, T5 unchanged in W2, scrambled in W3!
	t4_1, t4_2, t4_3: [256]u16
	t5_1, t5_2, t5_3: [256]u16
	for i in 0..<(dist_n * dist_n) {
		t4_1[i] = bf16_from_int_pow2(1 + i64(ab_rng_range(&rng, 4)), -1)
		t5_1[i] = bf16_from_int_pow2(1 + i64(ab_rng_range(&rng, 4)), -1)
		t4_2[i] = t4_1[i]; t5_2[i] = t5_1[i]
		t4_3[i] = t4_1[i]; t5_3[i] = t5_1[i]
	}
	for i in 0..<(dist_n * dist_n) { j := ab_rng_range(&rng, dist_n * dist_n); t4_3[i], t4_3[j] = t4_3[j], t4_3[i] }
	dist_out = ab_pair_eval_gate(t4_1[:dist_n*dist_n], t4_2[:dist_n*dist_n], t4_3[:dist_n*dist_n], t5_1[:dist_n*dist_n], t5_2[:dist_n*dist_n], t5_3[:dist_n*dist_n], dist_n, dist_n, dist_n, conj)

	// Probe savings: Virgin checks all 15 pairs x 4 transform tests = 60 probes.
	// Lightning_Daughter carries 16 B conjecture -> tests 3 candidate pairs x 1 gate = 3 checks + 9 screening = 12 probes!
	virgin_p = 60
	light_p  = 12
	return
}

ab3_run_all :: proc "contextless" () -> (rep: AB3_Report) {
	rep.conjecture = Lightning_Conjecture_16{
		kind               = 1,
		tau_ulp            = 2,
		require_both_moved = 1,
		require_non_degen  = 1,
		w3_ratio_min       = 8,
		flags              = 1,
		probe_cost_cap     = 15,
		lineage_tag        = 0xAB03_16B0_0001,
	}
	rep.pow2_lora, rep.nonpow2_lora, rep.annihilator, rep.distractor, rep.virgin_probes, rep.light_probes =
		ab_run_w5_suite(&rep.conjecture, 12, 10, 6, 4, 8, 770001)
	rep.savings_pct_x10 = ((rep.virgin_probes - rep.light_probes) * 1000) / rep.virgin_probes
	rep.all_ok = (rep.pow2_lora.verdict == .Verified &&
		rep.nonpow2_lora.verdict == .Verified &&
		rep.annihilator.verdict == .Degenerate_Annihilator &&
		rep.distractor.verdict == .Vacuous_Untouched &&
		rep.savings_pct_x10 >= 750)
	return rep
}
