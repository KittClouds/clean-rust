package camp_fang_a002

// ============================================================================
// Block G4 · Non-Commutative Operator & Lie-Bracket Factorization (32,768 eps).
// 1,024 seeds x 4 operator-chain algebras x 8 configs:
//   Alg 0: GF2_Involution_Pair   (4x4 binary matrices over GF(2))
//   Alg 1: Walsh_Projector_Chain (4x4 integer Hadamard-like projectors / signed perms)
//   Alg 2: SL3_Z_Unimodular_Pair (3x3 exact determinant-1 integer shear matrices)
//   Alg 3: Commuting_Equiv_Control ([A, B] == 0 -> MUST flag quotient ambiguity!)
// Configs (0..7): chain_len in {2,3,4} x mode (0=identify_and_order, 1=capsule_replay) + extra pair
//   cfg = (len_tier 0..3 -> 2,3,4,4_noisy) | (replay_mode << 2)
// ============================================================================

import bus "../../victy/victy_bus"

Mat3_I64 :: [3][3]i64

fg2_m3_eye :: proc "contextless" () -> Mat3_I64 {
	return Mat3_I64{{1, 0, 0}, {0, 1, 0}, {0, 0, 1}}
}

fg2_m3_mul :: proc "contextless" (a, b: Mat3_I64) -> (c: Mat3_I64) {
	for i in 0 ..< 3 {
		for j in 0 ..< 3 {
			c[i][j] = a[i][0]*b[0][j] + a[i][1]*b[1][j] + a[i][2]*b[2][j]
		}
	}
	return c
}

fg2_m3_mul_gf2 :: proc "contextless" (a, b: Mat3_I64) -> (c: Mat3_I64) {
	for i in 0 ..< 3 {
		for j in 0 ..< 3 {
			c[i][j] = (a[i][0]*b[0][j] + a[i][1]*b[1][j] + a[i][2]*b[2][j]) & 1
		}
	}
	return c
}

fg2_m3_eq :: proc "contextless" (a, b: Mat3_I64) -> bool {
	for i in 0 ..< 3 { for j in 0 ..< 3 { if a[i][j] != b[i][j] { return false } } }
	return true
}

fg2_m3_comm_norm :: proc "contextless" (a, b: Mat3_I64, is_gf2: bool) -> i32 {
	ab := fg2_m3_mul_gf2(a, b) if is_gf2 else fg2_m3_mul(a, b)
	ba := fg2_m3_mul_gf2(b, a) if is_gf2 else fg2_m3_mul(b, a)
	acc: i64 = 0
	for i in 0 ..< 3 {
		for j in 0 ..< 3 {
			d := (ab[i][j] ~ ba[i][j]) if is_gf2 else fg2_iabs64(ab[i][j] - ba[i][j])
			acc += d
		}
	}
	return fg2_clamp_i32(acc)
}

fg2_m3_apply_alg :: proc "contextless" (alg: u8, a, b: Mat3_I64) -> Mat3_I64 {
	return fg2_m3_mul_gf2(a, b) if alg == 0 else fg2_m3_mul(a, b)
}

// Library of 4 elementary basis generators per algebra (so word search over {0..3}^L <= 256 words is exact!)
fg2_g4_gen :: proc "contextless" (alg: u8, op_id: u8) -> Mat3_I64 {
	switch alg {
	case 0: // GF2_Involution_Pair (non-commuting 3x3 binary involutions!)
		switch op_id {
		case 0: return Mat3_I64{{1, 1, 0}, {0, 1, 0}, {0, 0, 1}}
		case 1: return Mat3_I64{{1, 0, 0}, {1, 1, 0}, {0, 0, 1}}
		case 2: return Mat3_I64{{1, 0, 0}, {0, 1, 1}, {0, 0, 1}}
		}
		return Mat3_I64{{1, 0, 1}, {0, 1, 0}, {0, 0, 1}}
	case 1: // Walsh_Projector_Chain (signed permutations / reflections — non-commuting!)
		switch op_id {
		case 0: return Mat3_I64{{0, 1, 0}, {1, 0, 0}, {0, 0, 1}}
		case 1: return Mat3_I64{{1, 0, 0}, {0, -1, 0}, {0, 0, 1}}
		case 2: return Mat3_I64{{1, 0, 0}, {0, 0, 1}, {0, 1, 0}}
		}
		return Mat3_I64{{-1, 0, 0}, {0, 1, 0}, {0, 0, 1}}
	case 2: // SL3_Z_Unimodular_Pair (exact det=1 integer shears — Heisenberg subalgebra!)
		switch op_id {
		case 0: return Mat3_I64{{1, 1, 0}, {0, 1, 0}, {0, 0, 1}}
		case 1: return Mat3_I64{{1, 0, 0}, {0, 1, 1}, {0, 0, 1}}
		case 2: return Mat3_I64{{1, 0, 1}, {0, 1, 0}, {0, 0, 1}}
		}
		return Mat3_I64{{1, 0, 0}, {1, 1, 0}, {0, 0, 1}}
	}
	// Alg 3: Commuting_Equiv_Control (strictly diagonal matrices -> [A, B] == 0 ALWAYS!)
	switch op_id {
	case 0: return Mat3_I64{{2, 0, 0}, {0, 1, 0}, {0, 0, 1}}
	case 1: return Mat3_I64{{1, 0, 0}, {0, 2, 0}, {0, 0, 1}}
	case 2: return Mat3_I64{{1, 0, 0}, {0, 1, 0}, {0, 0, 2}}
	}
	return Mat3_I64{{1, 0, 0}, {0, -1, 0}, {0, 0, 1}}
}

fg2_g4_compose :: proc "contextless" (alg: u8, ops: []u8) -> Mat3_I64 {
	m := fg2_m3_eye()
	for op in ops { m = fg2_m3_apply_alg(alg, fg2_g4_gen(alg, op), m) }
	return m
}

FG2_G4_Ctx :: struct {
	mm_v : bus.Mother_Constitutional_State,
}

@(private)
fg2_g4_range :: proc(out: []FG2_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr) {
	ctx := (^FG2_G4_Ctx)(ctx_ptr)
	m_anc := fg2_mother_words(&ctx.mm_v)
	lens := [4]int{2, 3, 4, 4}

	for idx in lo ..< hi {
		mp := fg2_mother_words(&ctx.mm_v)
		fl: u16 = FG2_FLAG_MOTHER_OK if fg2_mother_eq(&mp, &m_anc) else 0
		cfg := u8(idx & 7)
		t1 := idx >> 3
		alg := u8(t1 & 3)
		sid := u32(t1 >> 2)
		len_tier := int(cfg & 3)
		L := lens[len_tier]
		is_replay := ((cfg >> 2) & 1) != 0
		noisy_probe := (len_tier == 3)

		rng := fg2_rng_init(FG2_SALT_G4 ~ 0x4000_0000 ~ (u64(sid) << 8) ~ (u64(alg) << 24) ~ u64(cfg))
		true_word: [4]u8
		for k in 0 ..< L { true_word[k] = u8(fg2_rng_range(&rng, 4)) }
		// Ensure distinct consecutive pair at least on first two ops for non-commuting algebras
		if L >= 2 && alg < 3 && true_word[0] == true_word[1] {
			true_word[1] = (true_word[0] + 1) & 3
		}
		target := fg2_g4_compose(alg, true_word[:L])
		if noisy_probe {
			// Flip one entry by +1 in observation to test honest non-identifiability / mismatch
			target[0][2] += 1
			if alg == 0 { target[0][2] &= 1 }
		}

		// Compute commutator norm between first two operators in true word
		comm := fg2_m3_comm_norm(fg2_g4_gen(alg, true_word[0]), fg2_g4_gen(alg, true_word[1]), alg == 0)
		if comm == 0 { fl |= FG2_FLAG_COMMUTE }

		// Exhaustive factor search over all 4^L words (max 256 words!)
		// Counts ALL equivalent words achieving exact matrix equality -> exposes quotient ambiguity!
		n_words := 1 << uint(2 * L)
		match_cnt := 0
		exact_order_match := false
		best_word: [4]u8
		for w_code in 0 ..< n_words {
			cand: [4]u8
			tmp := w_code
			for k in 0 ..< L { cand[k] = u8(tmp & 3); tmp >>= 2 }
			mc := fg2_g4_compose(alg, cand[:L])
			if fg2_m3_eq(mc, target) {
				if match_cnt == 0 { best_word = cand }
				match_cnt += 1
			}
		}
		if match_cnt > 0 {
			same := true
			for k in 0 ..< L { if best_word[k] != true_word[k] { same = false; break } }
			exact_order_match = same
		}

		// Build <= 64 B operator-chain capsule & verify standalone replay!
		cap: FG2_Capsule_64
		cap.magic = 0x3447_4E54 // "TNG4"
		cap.version = 1; cap.block_id = 4; cap.kind_id = alg
		cap.payload[0] = u8(L)
		for k in 0 ..< L { cap.payload[1 + k] = best_word[k] }
		cap.lineage_tag = 0x544E_4734_0000_0000 | (u64(alg) << 24) | u64(sid)
		fg2_seal_capsule(&cap)

		replay_ok := false
		if is_replay && match_cnt > 0 {
			rep_m := fg2_g4_compose(alg, cap.payload[1 : 1 + int(cap.payload[0])])
			replay_ok = fg2_m3_eq(rep_m, target)
		}

		// Status: 0=refused/ambiguous (commuting multi-match OR no exact factor), 1=unique exact, 2=non-unique
		st: u8 = 0
		if match_cnt == 0 {
			st = 0; fl |= FG2_FLAG_REFUSED
		} else if match_cnt == 1 {
			st = 1; fl |= FG2_FLAG_EXACT
		} else {
			// Must NOT claim unique order when multiple words yield identical matrix!
			st = 2; fl |= FG2_FLAG_REFUSED
		}
		if is_replay && !replay_ok && match_cnt > 0 { st = 0 }

		out[idx] = FG2_Episode_Rec_64{
			block_id = 4, world_or_alg = alg, policy_or_mode = cfg, aux_tag = u8(L),
			status_code = st, stolen_id = best_word[0], flags = fl, seed_id = sid,
			ticks_or_probes = u32(L), billed_ops = u32(n_words),
			metric_a_q10 = i32(match_cnt), metric_b_q10 = 1000 if exact_order_match else 0,
			metric_c_i32 = comm, metric_d_i32 = 1 if (match_cnt == 1 && exact_order_match) else 0,
			metric_e_i32 = 64,
			capsule_digest = cap.digest_u64,
			etho_digest = fg2_mix64(u64(match_cnt) | (u64(comm) << 16), cap.digest_u64),
			final_state_h = cap.digest_u64,
		}
	}
}

fg2_run_g4 :: proc(out: []FG2_Episode_Rec_64, n_threads: int) {
	ctx := FG2_G4_Ctx{mm_v = fg2_make_mother()}
	fg2_run_parallel(out, n_threads, &ctx, fg2_g4_range)
}

fg2_build_g4_capsule :: proc() -> (cap: FG2_Capsule_64) {
	// Export canonical Heisenberg SL3_Z commutator chain [E01, E12] = E02 (<= 64 B)
	cap.magic = 0x3447_4E54
	cap.version = 1; cap.block_id = 4; cap.kind_id = 2
	cap.payload[0] = 2; cap.payload[1] = 0; cap.payload[2] = 1
	cap.lineage_tag = 0x544E_4734_0000_0001
	fg2_seal_capsule(&cap)
	return cap
}
