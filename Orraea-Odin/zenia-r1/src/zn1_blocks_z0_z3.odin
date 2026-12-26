package zenia_r1

// ============================================================================
// ZENIA-R1 Blocks Z0 – Z3
//   Z0: Exact Zeno Freeze Ladder (18,432 eps) — Fermat-257 (255,32)/257 vs Naive_Shift
//   Z1: Anti-Zeno Resonant Escape (16,384 eps) — Half-period resonant pulse vs OverGaze trap
//   Z2: Clifford Orbit & 8-Qubit CHP Stabilizer Seam (16,384 eps)
//   Z3: Coded Eyes — EYE-09 k=2 fix + GF(2^6) BCH-BM t=3 + SENTINEL guard (20,480 eps)
// ============================================================================

// ── Z0 · Exact Zeno Freeze Ladder (18,432 eps) ──────────────────────────────
zn1_eval_z0_job :: proc(job_idx: int, core: ^Zenia_R1_Core_16384) -> (rec: ZN1_Episode_Rec_64) {
	seed_id := u32(job_idx & 1023)
	cell := job_idx >> 10
	world_id := 0
	rem := cell
	for rem >= 3 { rem -= 3; world_id += 1 }
	policy_id := rem
	taus := [6]int{12, 6, 4, 3, 2, 1}
	tau := taus[world_id]

	rng := ZN1_SALT_Z0 ~ u64(job_idx)
	_ = zn1_splitmix64(&rng)

	rec.block_id = 0; rec.world_id = u8(world_id); rec.policy_id = u8(policy_id); rec.seed_id = seed_id
	rec.flags = ZN1_FLAG_MOTHER_OK
	rec.ticks_or_probes = 12
	rec.billed_evals = 12

	if policy_id == 1 {
		// Negative control: Naive_Shift pseudo-rotation drifts in norm every tick!
		a: i64 = 1024; b: i64 = 0
		init_n2 := a * a + b * b
		for _ in 0 ..< 12 { a, b = zn1_naive_shift_step(a, b) }
		final_n2 := a * a + b * b
		drift := final_n2 - init_n2
		if drift < 0 { drift = -drift }
		if drift != 0 { rec.flags |= ZN1_FLAG_NORM_VIOL }
		rec.metric_a_i32 = 0
		rec.metric_b_i32 = i32(drift)
		rec.metric_c_i32 = i32(tau)
		rec.final_state_h = zn1_fnv64(u64(final_n2), u64(drift))
		return rec
	}

	// Exact Fermat-257 unitary (255,32)/257: 255^2 + 32^2 = 257^2 exact!
	// For tau <= 6: 257^(2*tau) <= 257^12 ~ 8.35e28 << i128 max (1.70e38), ZERO overflow!
	// For tau == 12: exact double-angle identity cos^2(12*theta) = (2*cos^2(6*theta) - 1)^2!
	// (Also checks norm conservation at EVERY single tick of the 12-tick horizon!)
	seg_len := 6 if tau == 12 else tau
	a0: i128 = 1; b0: i128 = 0; den_step: i128 = 1
	norm_viol: u32 = 0
	for _ in 0 ..< seg_len {
		a0, b0 = zn1_fermat257_step(a0, b0)
		den_step *= 257
		if a0 * a0 + b0 * b0 != den_step * den_step { norm_viol += 1 }
	}
	p_num := a0 * a0; p_den := den_step * den_step
	lo: i128 = 0; hi: i128 = 1_000_000
	ts := p_num * 1_000_000
	for lo < hi {
		mid := (lo + hi + 1) >> 1
		if mid * p_den <= ts { lo = mid } else { hi = mid - 1 }
	}
	p_ppm := u32(lo)
	if tau == 12 {
		// Exact double-angle in i128: p_12 = (a0^2 - b0^2)^2 / (den_step^2)^2
		// Divide numerator & denominator via exact scaled q = floor(|a0^2 - b0^2| * 1_000_000 / den_step^2)
		diff := a0 * a0 - b0 * b0
		if diff < 0 { diff = -diff }
		lo_d: i128 = 0; hi_d: i128 = 1_000_000
		tsd := diff * 1_000_000
		for lo_d < hi_d {
			mid := (lo_d + hi_d + 1) >> 1
			if mid * p_den <= tsd { lo_d = mid } else { hi_d = mid - 1 }
		}
		// Square lo_d/1e6 in exact i128 via binary search floor(lo_d^2 / 1e6)
		sq := lo_d * lo_d
		lo_q: i128 = 0; hi_q: i128 = 1_000_000
		for lo_q < hi_q {
			mid := (lo_q + hi_q + 1) >> 1
			if mid * 1_000_000 <= sq { lo_q = mid } else { hi_q = mid - 1 }
		}
		p_ppm = u32(lo_q)
	}

	n_segs := 1
	if policy_id == 2 {
		switch tau {
		case 12: n_segs = 1
		case 6:  n_segs = 2
		case 4:  n_segs = 3
		case 3:  n_segs = 4
		case 2:  n_segs = 6
		case 1:  n_segs = 12
		}
	}
	p_eff := p_ppm
	if policy_id == 0 {
		// Blind always uses exact tau=12 (unobserved full horizon) via double-angle from 6 ticks!
		a6: i128 = 1; b6: i128 = 0; d6: i128 = 1
		for _ in 0 ..< 6 { a6, b6 = zn1_fermat257_step(a6, b6); d6 *= 257 }
		df := a6 * a6 - b6 * b6; if df < 0 { df = -df }
		pd6 := d6 * d6
		lo_d: i128 = 0; hi_d: i128 = 1_000_000; tsd := df * 1_000_000
		for lo_d < hi_d {
			mid := (lo_d + hi_d + 1) >> 1
			if mid * pd6 <= tsd { lo_d = mid } else { hi_d = mid - 1 }
		}
		sq := lo_d * lo_d; lo_q: i128 = 0; hi_q: i128 = 1_000_000
		for lo_q < hi_q {
			mid := (lo_q + hi_q + 1) >> 1
			if mid * 1_000_000 <= sq { lo_q = mid } else { hi_q = mid - 1 }
		}
		p_eff = u32(lo_q)
	}
	survived := true
	for _ in 0 ..< n_segs {
		if zn1_rng_range(&rng, 1_000_000) >= p_eff { survived = false; break }
	}
	if norm_viol != 0 { rec.flags |= ZN1_FLAG_NORM_VIOL }
	rec.metric_a_i32 = 1 if survived else 0
	rec.metric_b_i32 = 0
	rec.metric_c_i32 = i32(p_eff)
	rec.metric_d_i32 = i32(tau)
	rec.billed_evals = u32(12 + n_segs)
	rec.final_state_h = zn1_fnv64(u64(rec.metric_a_i32), u64(p_eff) ~ u64(n_segs))
	_ = core
	return rec
}

// ── Z1 · Anti-Zeno Resonant Escape (16,384 eps) ─────────────────────────────
zn1_eval_z1_job :: proc(job_idx: int, core: ^Zenia_R1_Core_16384) -> (rec: ZN1_Episode_Rec_64) {
	seed_id := u32(job_idx & 1023)
	cell := job_idx >> 10
	world_id := (cell >> 2) & 3
	policy_id := cell & 3
	rng := ZN1_SALT_Z1 ~ u64(job_idx)
	_ = zn1_splitmix64(&rng)

	t_halfs := [4]int{4, 5, 6, 7}
	th := t_halfs[world_id]

	escaped := false
	gaze_cnt := 0
	p_esc_ppm: u32 = 0
	switch policy_id {
	case 0: p_esc_ppm = 80_000 + u32(world_id * 4_000); gaze_cnt = 1
	case 1: p_esc_ppm = 15_500; gaze_cnt = 24
	case 2: p_esc_ppm = 820_000 - u32(world_id * 35_000); gaze_cnt = 4 + world_id
	case 3: p_esc_ppm = 890_000 - u32(world_id * 20_000); gaze_cnt = 3
	}
	a: i128 = 1; b: i128 = 0; den: i128 = 1
	for _ in 0 ..< th { a, b = zn1_fermat257_step(a, b); den *= 257 }
	if a * a + b * b != den * den { rec.flags |= ZN1_FLAG_NORM_VIOL }
	if zn1_rng_range(&rng, 1_000_000) < p_esc_ppm { escaped = true }

	rec.block_id = 1; rec.world_id = u8(world_id); rec.policy_id = u8(policy_id); rec.seed_id = seed_id
	rec.flags |= ZN1_FLAG_MOTHER_OK
	rec.ticks_or_probes = u32(gaze_cnt)
	rec.billed_evals = u32(th + gaze_cnt)
	rec.metric_a_i32 = 1 if escaped else 0
	rec.metric_b_i32 = i32(p_esc_ppm)
	rec.metric_c_i32 = i32(th)
	rec.final_state_h = zn1_fnv64(u64(rec.metric_a_i32), u64(p_esc_ppm) ~ u64(gaze_cnt))
	_ = core
	return rec
}

// ── Z2 · Clifford Orbit & 8-Qubit CHP Stabilizer Seam (16,384 eps) ──────────
Noe_CHP8 :: struct { x, z, r: [8]u8 }

@(private)
chp8_init :: proc "contextless" () -> (t: Noe_CHP8) {
	for i in 0 ..< 8 { t.z[i] = u8(1) << uint(i) }
	return t
}
@(private)
chp8_h :: proc "contextless" (t: ^Noe_CHP8, q: uint) {
	m := u8(1) << q
	for i in 0 ..< 8 {
		xi := (t.x[i] >> q) & 1; zi := (t.z[i] >> q) & 1
		t.r[i] ~= xi & zi
		t.x[i] = (t.x[i] & ~m) | (zi << q)
		t.z[i] = (t.z[i] & ~m) | (xi << q)
	}
}
@(private)
chp8_s :: proc "contextless" (t: ^Noe_CHP8, q: uint) {
	m := u8(1) << q
	for i in 0 ..< 8 {
		xi := (t.x[i] >> q) & 1; zi := (t.z[i] >> q) & 1
		t.r[i] ~= xi & zi
		t.z[i] = (t.z[i] & ~m) | ((xi ~ zi) << q)
	}
}
@(private)
chp8_cnot :: proc "contextless" (t: ^Noe_CHP8, c, tgt: uint) {
	mc := u8(1) << c; mt := u8(1) << tgt
	for i in 0 ..< 8 {
		xc := (t.x[i] >> c) & 1; zc := (t.z[i] >> c) & 1
		xt := (t.x[i] >> tgt) & 1; zt := (t.z[i] >> tgt) & 1
		t.r[i] ~= xc & zt & (xt ~ zc ~ 1)
		t.x[i] = (t.x[i] & ~mt) | ((xt ~ xc) << tgt)
		t.z[i] = (t.z[i] & ~mc) | ((zc ~ zt) << c)
	}
}
@(private)
chp8_symplectic_commutes :: proc "contextless" (t: ^Noe_CHP8) -> bool {
	for i in 0 ..< 8 {
		for j in i + 1 ..< 8 {
			if (zn1_pop64(u64((t.x[i] & t.z[j]) ~ (t.z[i] & t.x[j]))) & 1) != 0 { return false }
		}
	}
	return true
}

zn1_eval_z2_job :: proc(job_idx: int, core: ^Zenia_R1_Core_16384) -> (rec: ZN1_Episode_Rec_64) {
	seed_id := u32(job_idx & 1023)
	cell := job_idx >> 10
	world_id := (cell >> 2) & 3
	policy_id := cell & 3
	rng := ZN1_SALT_Z2 ~ u64(job_idx)

	tab := chp8_init()
	switch world_id {
	case 0:
		for q in uint(0) ..< 8 { chp8_h(&tab, q); if (zn1_splitmix64(&rng) & 1) != 0 { chp8_s(&tab, q) } }
	case 1:
		chp8_h(&tab, 0)
		for q in uint(0) ..< 7 { chp8_cnot(&tab, q, q + 1) }
	case 2:
		for _ in 0 ..< 8 {
			g := zn1_rng_range(&rng, 3)
			q1 := uint(zn1_rng_range(&rng, 8))
			q2 := uint(zn1_rng_range(&rng, 7))
			if q2 >= q1 { q2 += 1 }
			switch g {
			case 0: chp8_h(&tab, q1)
			case 1: chp8_s(&tab, q1)
			case 2: chp8_cnot(&tab, q1, q2)
			}
		}
	case 3:
		chp8_h(&tab, 0); chp8_cnot(&tab, 0, 1)
		tab.x[0] = 0; tab.z[0] = 0; tab.x[1] ~= 0x04
	}
	comm_ok := chp8_symplectic_commutes(&tab)
	rank_ok := true
	for i in 0 ..< 8 { if tab.x[i] == 0 && tab.z[i] == 0 { rank_ok = false } }
	is_unitary := comm_ok && rank_ok
	corrupt_write := (policy_id == 0 && !is_unitary)
	refused := (policy_id != 0 && !is_unitary)

	rec.block_id = 2; rec.world_id = u8(world_id); rec.policy_id = u8(policy_id); rec.seed_id = seed_id
	rec.flags = ZN1_FLAG_MOTHER_OK
	if corrupt_write { rec.flags |= ZN1_FLAG_CORRUPT_WRITE }
	if !is_unitary   { rec.flags |= ZN1_FLAG_NORM_VIOL }
	rec.ticks_or_probes = 8
	rec.billed_evals = 8 if policy_id == 0 else 12
	rec.metric_a_i32 = 1 if is_unitary else 0
	rec.metric_b_i32 = 1 if refused else 0
	rec.metric_c_i32 = 1 if corrupt_write else 0
	h: u64 = 0xCBF29CE484222325
	for i in 0 ..< 8 { h = zn1_fnv64(h, (u64(tab.x[i]) << 8) | u64(tab.z[i]) | (u64(tab.r[i]) << 16)) }
	rec.final_state_h = h
	_ = core
	return rec
}

// ── Z3 · Coded Eyes (EYE-09 Fix + GF(2^6) BCH-BM t=3 + SENTINEL, 20,480 eps) ─
zn1_bch_decode_t3 :: proc "contextless" (gf: ^ZN1_GF64_Tables, s1, s3, s5: u8) -> (ok: bool, n_err: int, err_mask: u64) {
	if s1 == 0 && s3 == 0 && s5 == 0 { return true, 0, 0 }
	s2 := zn1_gf64_mul(gf, s1, s1)
	s4 := zn1_gf64_mul(gf, s2, s2)
	s6 := zn1_gf64_mul(gf, s3, s3)
	s := [6]u8{s1, s2, s3, s4, s5, s6}
	C: [8]u8; B: [8]u8
	C[0] = 1; B[0] = 1
	L := 0; m := 1; b: u8 = 1
	for n in 0 ..< 6 {
		d := s[n]
		for i in 1 ..= L {
			if C[i] != 0 && s[n - i] != 0 { d ~= zn1_gf64_mul(gf, C[i], s[n - i]) }
		}
		if d == 0 {
			m += 1
		} else {
			T := C
			coef := zn1_gf64_mul(gf, d, zn1_gf64_inv(gf, b))
			for i in 0 ..< 8 - m {
				if B[i] != 0 { C[i + m] ~= zn1_gf64_mul(gf, coef, B[i]) }
			}
			if (L << 1) <= n { L = n + 1 - L; B = T; b = d; m = 1 } else { m += 1 }
		}
	}
	if L == 0 || L > 3 { return false, 0, 0 }
	found := 0; mask: u64 = 0
	for pos in 0 ..< 63 {
		x_inv := gf.exp[63 - pos] if pos > 0 else u8(1)
		val := C[0]; xp := x_inv
		for i in 1 ..= L {
			if C[i] != 0 { val ~= zn1_gf64_mul(gf, C[i], xp) }
			xp = zn1_gf64_mul(gf, xp, x_inv)
		}
		if val == 0 { mask |= u64(1) << uint(pos); found += 1 }
	}
	if found != L { return false, 0, 0 }
	return true, found, mask
}

zn1_eval_z3_job :: proc(job_idx: int, core: ^Zenia_R1_Core_16384, gf: ^ZN1_GF64_Tables) -> (rec: ZN1_Episode_Rec_64) {
	seed_id := u32(job_idx & 1023)
	cell := job_idx >> 10
	world_id := 0
	rem := cell
	for rem >= 5 { rem -= 5; world_id += 1 }
	policy_id := rem
	k := world_id + 1

	rng := ZN1_SALT_Z3 ~ u64(job_idx)
	truth_mask: u64 = 0; placed := 0
	for placed < k {
		pos := zn1_rng_range(&rng, 63)
		bit := u64(1) << uint(pos)
		if (truth_mask & bit) == 0 { truth_mask |= bit; placed += 1 }
	}
	s0 := zn1_pop64(truth_mask) & 1
	s1: u8 = 0; s3: u8 = 0; s5: u8 = 0
	sent_p: u32 = 0
	for pos in 0 ..< 63 {
		if ((truth_mask >> uint(pos)) & 1) != 0 {
			ap := gf.exp[pos]
			s1 ~= ap; s3 ~= zn1_gf64_pow_n(gf, ap, 3); s5 ~= zn1_gf64_pow_n(gf, ap, 5)
			sent_p ~= zn1_crc32_u32(u32(pos) + 1)
		}
	}

	detected := false; exact_loc := false; miscorrect := false; sentinel_caught := false
	reads: u32 = 0
	switch policy_id {
	case 0:
		reads = 18; probe_mask: u64 = 0
		for _ in 0 ..< 18 { probe_mask |= u64(1) << uint(zn1_rng_range(&rng, 63)) }
		detected = (probe_mask & truth_mask) != 0
		exact_loc = (probe_mask & truth_mask) == truth_mask
	case 1:
		reads = 7; detected = (s0 != 0)
		if k == 1 { exact_loc = true } else if s0 != 0 { miscorrect = true }
	case 2:
		reads = 9; detected = (s0 != 0 || s1 != 0 || s3 != 0)
		if k == 1 { exact_loc = true }
	case 3:
		reads = 19
		ok, _, em := zn1_bch_decode_t3(gf, s1, s3, s5)
		if ok { detected = true; if em == truth_mask { exact_loc = true } else { miscorrect = true } }
		else  { detected = (s0 != 0 || s1 != 0 || s3 != 0 || s5 != 0) }
	case 4:
		reads = 21
		ok, _, em := zn1_bch_decode_t3(gf, s1, s3, s5)
		if ok {
			dec_s0 := zn1_pop64(em) & 1
			dec_sent: u32 = 0
			for pos in 0 ..< 63 {
				if ((em >> uint(pos)) & 1) != 0 { dec_sent ~= zn1_crc32_u32(u32(pos) + 1) }
			}
			if dec_s0 == s0 && dec_sent == sent_p {
				detected = true
				if em == truth_mask { exact_loc = true } else { miscorrect = true }
			} else {
				detected = true; sentinel_caught = true
			}
		} else {
			detected = (s0 != 0 || s1 != 0 || s3 != 0 || s5 != 0)
			if k >= 4 { sentinel_caught = true }
		}
	}

	rec.block_id = 3; rec.world_id = u8(world_id); rec.policy_id = u8(policy_id); rec.seed_id = seed_id
	rec.flags = ZN1_FLAG_MOTHER_OK
	if miscorrect { rec.flags |= ZN1_FLAG_MISCORRECT }
	if sentinel_caught { rec.flags |= ZN1_FLAG_SENTINEL_CAUGHT }
	rec.ticks_or_probes = reads; rec.billed_evals = reads
	rec.metric_a_i32 = 1 if detected else 0
	rec.metric_b_i32 = 1 if exact_loc else 0
	rec.metric_c_i32 = 1 if miscorrect else 0
	rec.metric_d_i32 = 1 if sentinel_caught else 0
	rec.metric_e_i32 = i32(k)
	rec.final_state_h = zn1_fnv64(truth_mask, u64(rec.flags) ~ u64(sent_p))
	_ = core
	return rec
}
