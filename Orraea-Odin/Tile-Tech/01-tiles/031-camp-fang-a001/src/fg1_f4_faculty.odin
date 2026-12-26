package camp_fang_a001

// ============================================================================
// Block F4 · Myne's Faculty Calculus & <= 64 B Tenaea Capsules (32,768 eps).
// 1,024 seeds x 4 interaction families x 8 train/transfer/guard configs:
//   Family 0: OR_Redundant_Mask (models a003/a004 has_spine redundancy)
//   Family 1: AND_3Way_Ghost
//   Family 2: Poison_SignFlip
//   Family 3: Adversarial_Structural_Mismatch (MANDATORY NEGATIVE CONTROL)
// Configs (0..7): bit0=raw_vs_abstract, bit1..2=shots(4,8,12,16), wait:
//   cfg = (shot_tier 0..3) | (guard_on << 2) -> 4 shot budgets x {guard off, on}!
// ============================================================================

import bus "../../victy/victy_bus"
import ml  "../../mallabor/src"

FG1_F4_Ctx :: struct {
	mm_v : bus.Mother_Constitutional_State,
}

// Evaluate true interaction law I(x) on 4-bit input x in 0..15 (returns -1 or +1).
// phase=0 is source domain; phase=1 is target unseen domain.
fg1_f4_true_law :: proc "contextless" (family: u8, x: u8, phase: u8) -> i8 {
	a := (x >> 0) & 1
	b := (x >> 1) & 1
	c := (x >> 2) & 1
	d := (x >> 3) & 1
	switch family {
	case 0: // OR_Redundant_Mask: (a | b) -> redundant mask over a, b!
		return 1 if (a | b) == 1 else -1
	case 1: // AND_3Way_Ghost: (a & b & c) ^ d (3-way interaction hidden inside 4 bits)
		return 1 if ((a & b & c) ~ d) == 1 else -1
	case 2: // Poison_SignFlip: (a ^ b) if c == 0 else -(a ^ b)
		v: i8 = 1 if (a ~ b) == 1 else -1
		return -v if c == 1 else v
	}
	// Family 3: Adversarial_Structural_Mismatch!
	// Source (phase=0) obeys (a ^ b) when d==0; Target (phase=1) tests d==1 pairs where law INVERTS!
	v: i8 = 1 if (a ~ b) == 1 else -1
	if phase == 1 && d == 1 { return -v }
	return v
}

fg1_f4_eval_capsule :: proc "contextless" (cap: ^FG1_Interaction_Capsule_64, x: u8) -> i32 {
	// Exact Mobius/ANF polynomial evaluation over subsets S of {0,1,2,3}
	acc: i32 = 0
	for s in u8(0) ..< 16 {
		if (x & s) == s { acc += i32(cap.anf_coeffs[s]) }
	}
	return acc
}

// Distill <= 64 B ANF capsule from observed source triples via exact Mobius transform
// (only sees observed subset mask; unseen target bits remain 0 -> exposes structural blind spot!).
fg1_f4_distill_capsule :: proc "contextless" (obs_vals: [16]i8, obs_mask: u16, family_hint: u8, guard_on: bool, seed_id: u32) -> (cap: FG1_Interaction_Capsule_64) {
	cap.magic = 0x3146_4E54
	cap.version = 1
	cap.family_hint = family_hint
	cap.guard_mode = 1 if guard_on else 0
	cap.lineage_tag = 0x544E_4631_0000_0000 | (u64(family_hint) << 24) | u64(seed_id)

	// Fast Mobius transform on observed truth table (unobserved entries treated as 0 = parsimonious null)
	f: [16]i32
	shots: u16 = 0
	for x in u8(0) ..< 16 {
		if ((obs_mask >> uint(x)) & 1) != 0 {
			f[x] = i32(obs_vals[x])
			shots += 1
		}
	}
	for b in u8(0) ..< 4 {
		for m in u8(0) ..< 16 {
			if ((m >> b) & 1) != 0 {
				f[m] -= f[m ~ (u8(1) << b)]
			}
		}
	}
	// Truncate to sparse high-magnitude terms fitting cleanly in i8 [-64..64]
	// (parsimonious cap keeps 64 B capsule low-rank; drops tiny residuals)
	for s in u8(0) ..< 16 {
		v := f[s]
		if v > 64 { v = 64 }
		if v < -64 { v = -64 }
		cap.anf_coeffs[s] = i8(v)
	}
	cap.train_shots = shots
	// Measure source fit error + structural signature hash (tracks which feature bits varied in training!)
	var_bits: u8 = 0
	first_seen: i32 = -1
	for x in u8(0) ..< 16 {
		if ((obs_mask >> uint(x)) & 1) != 0 {
			if first_seen < 0 { first_seen = i32(x) }
			else { var_bits |= x ~ u8(first_seen) }
			pred: i8 = 1 if fg1_f4_eval_capsule(&cap, x) >= 0 else -1
			if pred != obs_vals[x] { cap.train_err += 1 }
		}
	}
	cap.sig_hash = u64(var_bits) | (u64(obs_mask) << 16)
	cap.confidence_q10 = i32(((int(shots) - int(cap.train_err)) * 1024) / max(1, int(shots)))
	raw := ([^]u8)(&cap)[:64]
	cap.digest_u64 = fg1_fnv_bytes(raw[0:56])
	return cap
}

fg1_f4_run_one :: proc(family: u8, cfg: u8, seed_id: u32) -> (acc_pm: i32, l1_err: i32, cap_bytes: i32, refusals: i32, status: u8, refused: bool, cap_dig: u64, dig: u64, fsh: u64, out_cap: FG1_Interaction_Capsule_64) {
	shot_counts := [4]int{4, 8, 12, 16}
	shots := shot_counts[cfg & 3]
	guard_on := ((cfg >> 2) & 1) != 0
	rng := fg1_rng_init(FG1_SALT_F4 ~ u64(seed_id) ~ (u64(family) << 24))

	// Construct training pool: for Family 3 (Adversarial_Structural_Mismatch),
	// source pool is strictly restricted to d==0 (8 states) so structural shift on d==1 is genuinely unseen!
	pool: [16]u8; plen := 0
	for x in u8(0) ..< 16 {
		if family == 3 && ((x >> 3) & 1) == 1 { continue }
		pool[plen] = x; plen += 1
	}
	for i := plen - 1; i > 0; i -= 1 {
		j := fg1_rng_range(&rng, i + 1)
		tmp := pool[i]; pool[i] = pool[j]; pool[j] = tmp
	}
	obs_vals: [16]i8
	obs_mask: u16 = 0
	use_n := shots if shots <= plen else plen
	for i in 0 ..< use_n {
		x := pool[i]
		obs_mask |= u16(1) << uint(x)
		obs_vals[x] = fg1_f4_true_law(family, x, 0)
	}

	out_cap = fg1_f4_distill_capsule(obs_vals, obs_mask, family, guard_on, seed_id)
	cap_bytes = size_of(FG1_Interaction_Capsule_64)
	cap_dig = out_cap.digest_u64
	// Guard extracts which input bits actually varied during training (ood detector!)
	seen_var_bits := u8(out_cap.sig_hash & 0xF)

	// Evaluate blind on target set:
	// Families 0..2: all 16 states (phase=1 == phase=0)
	// Family 3: the 8 inverted unseen d==1 states!
	hits := 0; eval_n := 0
	dig = 0xCBF2_9CE4_8422_2325
	for x in u8(0) ..< 16 {
		if family == 3 && ((x >> 3) & 1) == 0 { continue }
		if family != 3 && shots < 16 && ((obs_mask >> uint(x)) & 1) != 0 { continue }
		true_v := fg1_f4_true_law(family, x, 1)
		// Check if test pair excites an unobserved structural feature bit relative to training anchor
		ood := false
		if guard_on {
			for bit in u8(0) ..< 4 {
				if ((seen_var_bits >> bit) & 1) == 0 && ((x >> bit) & 1) == 1 {
					ood = true; break
				}
			}
		}
		eval_n += 1
		if ood {
			refusals += 1
			refused = true
			// Abstain cleanly: zero prediction (counts neither as wrong flip nor verified transfer)
			dig = fg1_mix64(dig, u64(x) | (u64(0xAA) << 16))
			continue
		}
		raw_p := fg1_f4_eval_capsule(&out_cap, x)
		pred: i8 = 1 if raw_p >= 0 else -1
		if pred == true_v { hits += 1 }
		l1_err += i32(fg1_iabs64(i64(raw_p - i32(true_v))))
		dig = fg1_mix64(dig, u64(x) | (u64(u8(pred)) << 8) | (u64(u8(true_v)) << 16))
	}
	answered := eval_n - int(refusals)
	acc_pm = i32((hits * 1000) / answered) if answered > 0 else 0
	if refused && answered == 0 {
		status = 0 // clean refusal on OOD structural mismatch!
	} else if acc_pm >= 850 {
		status = 1
	} else {
		status = 2 // silent inversion / failed transfer
	}
	fsh = fg1_mix64(cap_dig, u64(hits) | (u64(refusals) << 16) | (u64(eval_n) << 32))
	return
}

@(private)
fg1_f4_range :: proc(out: []FG1_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr) {
	ctx := (^FG1_F4_Ctx)(ctx_ptr)
	mm_anchor := fg1_mother_words(&ctx.mm_v)
	for idx in lo ..< hi {
		mp := fg1_mother_words(&ctx.mm_v)
		mok := fg1_mother_eq(&mp, &mm_anchor)
		cfg := u8(idx & 7)
		t1 := idx >> 3
		family := u8(t1 & 3)
		seed_id := u32(t1 >> 2)
		acc, l1e, cb, refc, st, ref, cdig, dg, fsh, _ := fg1_f4_run_one(family, cfg, seed_id)
		fl: u16 = 0
		if mok { fl |= FG1_FLAG_MOTHER_OK }
		if ref { fl |= FG1_FLAG_REFUSED }
		if st == 1 { fl |= FG1_FLAG_TRANSFER }
		shots_tbl := [4]int{4, 8, 12, 16}
		out[idx] = FG1_Episode_Rec_64{
			block_id = 4, world_or_arch = family, policy_or_stage = cfg, aux_tag = 0,
			status_code = st, stolen_rule_id = family, flags = fl, seed_id = seed_id,
			ticks_or_steps = u32(shots_tbl[cfg & 3]),
			evals_or_cost = u32(cb),
			metric_a_q10 = acc, metric_b_q10 = l1e, metric_c_i32 = cb, metric_d_i32 = refc,
			capsule_digest = cdig, etho_digest = dg, final_state_h = fsh,
		}
	}
}

fg1_run_f4 :: proc(out: []FG1_Episode_Rec_64, n_threads: int) {
	ctx := FG1_F4_Ctx{mm_v = fg1_mother_from_ml(ml.ml_make_mother())}
	fg1_run_parallel(out, n_threads, &ctx, fg1_f4_range)
}

// Export best verified <= 64 B interaction capsule (OR_Redundant_Mask, 16 shots, guard_on=true, seed 0)
fg1_build_faculty_capsule :: proc() -> FG1_Interaction_Capsule_64 {
	_, _, _, _, _, _, _, _, _, cap := fg1_f4_run_one(0, 7, 0)
	return cap
}
