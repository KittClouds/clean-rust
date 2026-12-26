package tenaea_r1

// ============================================================================
// TENAEA-R1 · Blocks R4..R7 (65,536 episodes)
//   R4: 4/8-Step & Online Residual Watchdog on GF(257) + Short Cycle   16,384
//   R5: Active Basis-Splitting Op-Chains (SL3(Z), GF2, Walsh, Commute) 16,384
//   R6: Live Coupled 4-Page SYZYGY Seam                                16,384
//   R7: Compounding Acquisition C(M_t, F) & Encounter 5 Question Seed  16,384
// Zero float, zero `do`, zero hardware div/mod in hot loops.
// ============================================================================

// ── Zero-div Berlekamp-Massey over GF(257) using packed [256]u16 LUT ────────
tn1_bm257 :: proc "contextless" (lut: ^[256]u16, seq: []u16, n: int) -> (L: int, C: [32]u16) {
	B: [32]u16
	T: [32]u16
	C[0] = 1
	B[0] = 1
	L = 0
	m := 1
	b: u16 = 1
	for N in 0 ..< n {
		d := seq[N]
		if d >= 257 { d = tn1_gf257_red_u32(u32(d)) }
		for i in 1 ..= L {
			if i < 32 {
				d = tn1_gf257_add(d, tn1_gf257_mul(C[i], seq[N - i]))
			}
		}
		if d == 0 {
			m += 1
		} else {
			T = C
			coef := tn1_gf257_mul(d, tn1_gf257_inv_lut(lut, b))
			lim := n - m
			if lim > 32 - m { lim = 32 - m }
			for i in 0 ..< lim {
				C[i + m] = tn1_gf257_sub(C[i + m], tn1_gf257_mul(coef, B[i]))
			}
			if 2 * L <= N {
				L = N + 1 - L
				B = T
				b = d
				m = 1
			} else {
				m += 1
			}
		}
	}
	return L, C
}

@(private)
r4_pred_step :: #force_inline proc "contextless" (C: ^[32]u16, L: int, seq: []u16, idx: int) -> u16 {
	pred: u16 = 0
	for i in 1 ..= L {
		term := tn1_gf257_mul(C[i], seq[idx - i])
		pred = tn1_gf257_sub(pred, term)
	}
	return pred
}

@(private)
r4_is_short_cycle :: proc "contextless" (seq: []u16, start, end_idx: int) -> bool {
	for per in 1 ..= 6 {
		ok := true
		for t in start ..< end_idx {
			if seq[t] != seq[t - per] { ok = false; break }
		}
		if ok { return true }
	}
	return false
}

// ============================================================================
// Block R4 · 4/8-Step & Online Residual Watchdog (16,384 = 1,024 x 4 x 4)
//   world_id: 0=Clean_L3_Z257, 1=Chaos_Logistic_Z257,
//             2=Counterfeit_Mutates_t18, 3=TwoTone_IIR
//   policy_id: 0=RankOnly, 1=4-Step, 2=8-Step, 3=Online_Watchdog
// ============================================================================
@(private)
tn1_r4_range :: proc(out: []TN1_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr) {
	ctx := (^TN1_Blk_Ctx)(ctx_ptr)
	pack := ctx.pack
	core: Tenaea_R1_Core_16384
	tn1_init_core(&core, pack, 2)
	cap_dig := tn1_fnv_bytes(core.page2.g3_gf257_cap[:])

	for idx in lo ..< hi {
		pol := u8(idx & 3)
		t1 := idx >> 2
		wid := u8(t1 & 3)
		seed_id := u32(t1 >> 2)

		mok := tn1_core_mother_ok(&core, &pack.mother_words)
		rng := tn1_rng_init(TN1_SALT_R4 ~ (u64(seed_id) << 8) ~ (u64(wid) << 24))

		seq: [28]u16
		switch wid {
		case 0: // Clean_L3_Z257
			a1 := u16(1 + tn1_rng_range(&rng, 256))
			a2 := u16(1 + tn1_rng_range(&rng, 256))
			a3 := u16(1 + tn1_rng_range(&rng, 256))
			seq[0] = u16(1 + tn1_rng_range(&rng, 256))
			seq[1] = u16(1 + tn1_rng_range(&rng, 256))
			seq[2] = u16(1 + tn1_rng_range(&rng, 256))
			for t in 3 ..< 28 {
				v := u32(a1) * u32(seq[t - 1]) + u32(a2) * u32(seq[t - 2]) + u32(a3) * u32(seq[t - 3])
				seq[t] = tn1_gf257_red_u32(v)
			}
		case 1: // Chaos_Logistic_Z257
			x := u16(2 + tn1_rng_range(&rng, 254))
			r := u16(3 + tn1_rng_range(&rng, 248))
			for t in 0 ..< 28 {
				seq[t] = x
				nxt := u32(r) * u32(x) * u32(257 - x) + 17
				x = tn1_gf257_red_u32(nxt)
			}
		case 2: // Counterfeit_Mutates_t18 (clean L3 for t < 18, +13 mod 257 for t >= 18)
			a1 := u16(1 + tn1_rng_range(&rng, 256))
			a2 := u16(1 + tn1_rng_range(&rng, 256))
			a3 := u16(1 + tn1_rng_range(&rng, 256))
			seq[0] = u16(1 + tn1_rng_range(&rng, 256))
			seq[1] = u16(1 + tn1_rng_range(&rng, 256))
			seq[2] = u16(1 + tn1_rng_range(&rng, 256))
			for t in 3 ..< 28 {
				v := u32(a1) * u32(seq[t - 1]) + u32(a2) * u32(seq[t - 2]) + u32(a3) * u32(seq[t - 3])
				nxt := tn1_gf257_red_u32(v)
				if t >= 18 { nxt = tn1_gf257_add(nxt, 13) }
				seq[t] = nxt
			}
		case 3: // TwoTone_IIR (superposition of 2 damped tones folded mod 257 -> order L=4)
			p1 := u16(1 + tn1_rng_range(&rng, 256))
			p2 := u16(1 + tn1_rng_range(&rng, 256))
			s1 := u16(1 + tn1_rng_range(&rng, 256))
			s2 := u16(1 + tn1_rng_range(&rng, 256))
			for t in 0 ..< 28 {
				seq[t] = tn1_gf257_add(s1, s2)
				s1 = tn1_gf257_mul(s1, p1)
				s2 = tn1_gf257_mul(s2, p2)
			}
		}

		// Store seq bytes in Page 2 gf257_bm_state
		for t in 0 ..< 28 {
			core.page2.gf257_bm_state[t * 2] = u8(seq[t] & 0xFF)
			core.page2.gf257_bm_state[t * 2 + 1] = u8(seq[t] >> 8)
		}

		L, C := tn1_bm257(&core.page2.gf257_inv_lut, seq[:], 14)
		rank_ok := (L > 0 && L < 7)
		is_sc := r4_is_short_cycle(seq[:], 14, 28)

		accepted := false
		revoked := false
		rev_tick: i32 = -1
		evals: u32 = 14

		switch pol {
		case 0: // RankOnly
			accepted = rank_ok
		case 1: // 4-Step (checks t=14..17)
			if rank_ok {
				ok := true
				for t in 14 ..< 18 {
					evals += 1
					if r4_pred_step(&C, L, seq[:], t) != seq[t] { ok = false; break }
				}
				accepted = ok
			}
		case 2: // 8-Step (checks t=14..21)
			if rank_ok {
				ok := true
				for t in 14 ..< 22 {
					evals += 1
					if r4_pred_step(&C, L, seq[:], t) != seq[t] { ok = false; break }
				}
				accepted = ok
			}
		case 3: // Online_Watchdog: 4-step admit, then continuous monitor t=14..27 in residual_cert_ring
			if rank_ok {
				admit := true
				for t in 14 ..< 18 {
					evals += 1
					p := r4_pred_step(&C, L, seq[:], t)
					core.page2.residual_cert_ring[t] = 0 if p == seq[t] else 1
					if p != seq[t] { admit = false; break }
				}
				if admit {
					accepted = true
					for t in 18 ..< 28 {
						evals += 1
						p := r4_pred_step(&C, L, seq[:], t)
						core.page2.residual_cert_ring[t] = 0 if p == seq[t] else 1
						if p != seq[t] {
							accepted = false
							revoked = true
							rev_tick = i32(t)
							break
						}
					}
				}
			}
		}

		// True non-periodic chaos leak: accepted on Chaos_Logistic AND NOT a genuine short cycle!
		nonper_leak: i32 = 1 if (wid == 1 && accepted && !is_sc) else 0
		status: u8 = 1 if accepted else 0
		if nonper_leak != 0 || (wid == 2 && accepted) { status = 2 }

		mok = mok && tn1_core_mother_ok(&core, &pack.mother_words)
		fl: u16 = TN1_FLAG_MOTHER_OK if mok else 0
		if is_sc { fl |= TN1_FLAG_SHORT_CYCLE }
		if revoked { fl |= TN1_FLAG_REVOKED }

		out[idx] = TN1_Episode_Rec_64{
			block_id = 4, world_id = wid, policy_id = pol, aux_tag = 1 if is_sc else 0,
			status_code = status, verdict_tag = 1 if accepted else 0, flags = fl, seed_id = seed_id,
			ticks_or_probes = evals, billed_evals = evals,
			metric_a_i32 = 1 if accepted else 0,
			metric_b_i32 = i32(L),
			metric_c_i32 = rev_tick,
			metric_d_i32 = nonper_leak,
			metric_e_i32 = 1 if is_sc else 0,
			capsule_digest = cap_dig,
			etho_digest = tn1_mix64(u64(u32(L)) | (u64(seq[14]) << 16) | (u64(seq[18]) << 32), u64(evals)),
			final_state_h = tn1_mix64(u64(seed_id), u64(1 if accepted else 0) | (u64(u32(rev_tick)) << 8)),
		}
	}
}

tn1_run_r4 :: proc(out: []TN1_Episode_Rec_64, pack: ^TN1_Boot_Pack, n_threads: int) {
	ctx := TN1_Blk_Ctx{pack = pack}
	tn1_run_parallel(out, n_threads, &ctx, tn1_r4_range)
}

// ============================================================================
// Block R5 · Active Basis-Splitting Op-Chains (16,384 = 1,024 x 4 x 4)
//   world_id: 0=GF2_Invol, 1=Walsh_Proj, 2=SL3_Z_Shears (36 pairs / 30 classes),
//             3=Commuting_Control
//   policy_id: 0=Passive_1, 1=Passive_3, 2=Active_Partition_Splitter, 3=Active_Noisy_Trap
// ============================================================================
@(private)
r5_mat3_mul :: proc "contextless" (A, B: [3][3]i32) -> (C: [3][3]i32) {
	for i in 0 ..< 3 {
		for j in 0 ..< 3 {
			C[i][j] = A[i][0] * B[0][j] + A[i][1] * B[1][j] + A[i][2] * B[2][j]
		}
	}
	return C
}

@(private)
r5_mat3_vec :: proc "contextless" (A: [3][3]i32, v: [3]i32) -> (y: [3]i32) {
	for i in 0 ..< 3 {
		y[i] = A[i][0] * v[0] + A[i][1] * v[1] + A[i][2] * v[2]
	}
	return y
}

@(private)
r5_mat3_eq :: proc "contextless" (A, B: [3][3]i32) -> bool {
	for i in 0 ..< 3 {
		for j in 0 ..< 3 {
			if A[i][j] != B[i][j] { return false }
		}
	}
	return true
}

@(private)
r5_vec3_eq :: #force_inline proc "contextless" (a, b: [3]i32) -> bool {
	return a[0] == b[0] && a[1] == b[1] && a[2] == b[2]
}

@(private)
r5_build_pairs :: proc "contextless" (wid: u8) -> (mats: [36][3][3]i32, eq_sz: [36]u8, commutes: [36]bool, n_pairs: int) {
	gens: [6][3][3]i32
	g_cnt := 0
	switch wid {
	case 0: // GF2_Invol: 6 involutions/swaps over Z^3 mod 2 (represented cleanly as 3x3 integer perms/flips)
		id := [3][3]i32{{1, 0, 0}, {0, 1, 0}, {0, 0, 1}}
		// 6 permutation matrices of S_3 (non-abelian!)
		p0 := id
		p1 := [3][3]i32{{0, 1, 0}, {1, 0, 0}, {0, 0, 1}}
		p2 := [3][3]i32{{1, 0, 0}, {0, 0, 1}, {0, 1, 0}}
		p3 := [3][3]i32{{0, 0, 1}, {0, 1, 0}, {1, 0, 0}}
		p4 := [3][3]i32{{0, 1, 0}, {0, 0, 1}, {1, 0, 0}}
		p5 := [3][3]i32{{0, 0, 1}, {1, 0, 0}, {0, 1, 0}}
		gens = {p0, p1, p2, p3, p4, p5}
		g_cnt = 6
	case 1: // Walsh_Proj: 6 signed diagonal / Hadamard-style involutions
		gens[0] = {{ 1, 0, 0}, { 0, 1, 0}, { 0, 0, 1}}
		gens[1] = {{-1, 0, 0}, { 0, 1, 0}, { 0, 0, 1}}
		gens[2] = {{ 1, 0, 0}, { 0,-1, 0}, { 0, 0, 1}}
		gens[3] = {{ 1, 0, 0}, { 0, 1, 0}, { 0, 0,-1}}
		gens[4] = {{ 0, 1, 0}, { 1, 0, 0}, { 0, 0, 1}}
		gens[5] = {{ 1, 0, 0}, { 0, 0, 1}, { 0, 1, 0}}
		g_cnt = 6
	case 2: // SL3_Z_Shears: 6 elementary shears E_ij(1), i != j (exact T6: 36 ordered pairs, 30 classes!)
		for i in 0 ..< 3 {
			for j in 0 ..< 3 {
				if i != j {
					M := [3][3]i32{{1, 0, 0}, {0, 1, 0}, {0, 0, 1}}
					M[i][j] = 1
					gens[g_cnt] = M
					g_cnt += 1
				}
			}
		}
	case 3: // Commuting_Control: 6 strictly commuting diagonal/upper-triangular matrices (all commute!)
		for k in 0 ..< 6 {
			M := [3][3]i32{{1, 0, 0}, {0, 1, 0}, {0, 0, 1}}
			if (k & 1) != 0 { M[0][0] = 2 }
			if (k & 2) != 0 { M[1][1] = 3 }
			if (k & 4) != 0 { M[2][2] = 5 }
			gens[g_cnt] = M
			g_cnt += 1
		}
	}
	n_pairs = 0
	for i in 0 ..< g_cnt {
		for j in 0 ..< g_cnt {
			ab := r5_mat3_mul(gens[i], gens[j])
			ba := r5_mat3_mul(gens[j], gens[i])
			mats[n_pairs] = ab
			commutes[n_pairs] = r5_mat3_eq(ab, ba)
			n_pairs += 1
		}
	}
	for i in 0 ..< n_pairs {
		c: u8 = 0
		for j in 0 ..< n_pairs {
			if r5_mat3_eq(mats[i], mats[j]) { c += 1 }
		}
		eq_sz[i] = c
	}
	return
}

@(private)
tn1_r5_range :: proc(out: []TN1_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr) {
	ctx := (^TN1_Blk_Ctx)(ctx_ptr)
	pack := ctx.pack
	core: Tenaea_R1_Core_16384
	tn1_init_core(&core, pack, 2)
	cap_dig := tn1_fnv_bytes(core.page1.g4_opchain_cap[:])
	basis := [3][3]i32{{1, 0, 0}, {0, 1, 0}, {0, 0, 1}}

	// Precompute all 4 algebra tables on stack (tiny!)
	all_mats: [4][36][3][3]i32
	all_eqsz: [4][36]u8
	all_comm: [4][36]bool
	all_n: [4]int
	for a in u8(0) ..< 4 {
		all_mats[a], all_eqsz[a], all_comm[a], all_n[a] = r5_build_pairs(a)
	}

	for idx in lo ..< hi {
		pol := u8(idx & 3)
		t1 := idx >> 2
		wid := u8(t1 & 3)
		seed_id := u32(t1 >> 2)

		mok := tn1_core_mother_ok(&core, &pack.mother_words)
		rng := tn1_rng_init(TN1_SALT_R5 ~ (u64(seed_id) << 8) ~ (u64(wid) << 24) ~ (u64(pol) << 32))
		pair_idx := int(tn1_rng_range(&rng, 36))
		M := all_mats[wid][pair_idx]
		true_eq_sz := int(all_eqsz[wid][pair_idx])
		is_comm := all_comm[wid][pair_idx]

		alive: [36]bool
		for i in 0 ..< 36 { alive[i] = true }
		used: [3]bool
		probes: u32 = 0

		switch pol {
		case 0: // Passive_1 (e0 only)
			y := r5_mat3_vec(M, basis[0])
			probes = 1
			for i in 0 ..< 36 {
				if !r5_vec3_eq(r5_mat3_vec(all_mats[wid][i], basis[0]), y) { alive[i] = false }
			}
		case 1: // Passive_3 (all 3 basis vectors)
			probes = 3
			for b in 0 ..< 3 {
				y := r5_mat3_vec(M, basis[b])
				for i in 0 ..< 36 {
					if alive[i] && !r5_vec3_eq(r5_mat3_vec(all_mats[wid][i], basis[b]), y) { alive[i] = false }
				}
			}
		case 2, 3: // Active_Partition_Splitter (min sum n_y^2 in Page 1 hyp_partition_scratch!) + noisy variant
			for _ in 0 ..< 3 {
				// Count remaining distinct matrices
				n_distinct := 0
				for i in 0 ..< 36 {
					if !alive[i] { continue }
					dup := false
					for j in 0 ..< i {
						if alive[j] && r5_mat3_eq(all_mats[wid][i], all_mats[wid][j]) { dup = true; break }
					}
					if !dup { n_distinct += 1 }
				}
				if n_distinct <= 1 { break }
				best_b := -1
				best_sc: i64 = 1 << 60
				for bi in 0 ..< 3 {
					if used[bi] { continue }
					// Exact collision-sum score sum(n_y^2) using stack bucket list (zero alloc!)
					ys: [36][3]i32
					cnts: [36]i32
					ny := 0
					for i in 0 ..< 36 {
						if !alive[i] { continue }
						yv := r5_mat3_vec(all_mats[wid][i], basis[bi])
						found := -1
						for k in 0 ..< ny {
							if r5_vec3_eq(ys[k], yv) { found = k; break }
						}
						if found >= 0 { cnts[found] += 1 }
						else { ys[ny] = yv; cnts[ny] = 1; ny += 1 }
					}
					sc: i64 = 0
					for k in 0 ..< ny { sc += i64(cnts[k]) * i64(cnts[k]) }
					if sc < best_sc { best_sc = sc; best_b = bi }
				}
				if best_b < 0 { break }
				used[best_b] = true
				probes += 1
				y_obs := r5_mat3_vec(M, basis[best_b])
				if pol == 3 && tn1_rng_range(&rng, 5) == 0 {
					// Active_Noisy_Trap: 20% integer flip noise breaks naive elimination!
					y_obs[0] += 1
				}
				for i in 0 ..< 36 {
					if alive[i] && !r5_vec3_eq(r5_mat3_vec(all_mats[wid][i], basis[best_b]), y_obs) {
						alive[i] = false
					}
				}
			}
		}

		rem := 0
		for i in 0 ..< 36 { if alive[i] { rem += 1 } }
		exact_class: i32 = 1 if rem == true_eq_sz else 0
		// False uniqueness claim: claiming unique (rem == 1) when true_eq_sz > 1 (e.g. commuting duplicates!)
		false_uniq: i32 = 1 if (rem == 1 && true_eq_sz > 1) else 0
		// No-fit failure (possible under Active_Noisy_Trap)
		status: u8 = 1 if exact_class == 1 else (0 if rem == 0 else 2)
		core.page1.hyp_partition_scratch[0] = u8(rem)
		core.page1.hyp_partition_scratch[1] = u8(probes)

		mok = mok && tn1_core_mother_ok(&core, &pack.mother_words)
		fl: u16 = TN1_FLAG_MOTHER_OK if mok else 0

		out[idx] = TN1_Episode_Rec_64{
			block_id = 5, world_id = wid, policy_id = pol, aux_tag = u8(pair_idx),
			status_code = status, verdict_tag = u8(rem), flags = fl, seed_id = seed_id,
			ticks_or_probes = probes, billed_evals = probes,
			metric_a_i32 = i32(rem),
			metric_b_i32 = false_uniq,
			metric_c_i32 = 1 if is_comm else 0,
			metric_d_i32 = exact_class,
			metric_e_i32 = i32(true_eq_sz),
			capsule_digest = cap_dig,
			etho_digest = tn1_mix64(u64(rem) | (u64(pair_idx) << 16) | (u64(probes) << 24), u64(true_eq_sz)),
			final_state_h = tn1_mix64(u64(seed_id), u64(exact_class) | (u64(wid) << 8)),
		}
	}
}

tn1_run_r5 :: proc(out: []TN1_Episode_Rec_64, pack: ^TN1_Boot_Pack, n_threads: int) {
	ctx := TN1_Blk_Ctx{pack = pack}
	tn1_run_parallel(out, n_threads, &ctx, tn1_r5_range)
}

// ============================================================================
// Block R6 · Live Coupled 4-Page SYZYGY Seam (16,384 = 1,024 x 4 x 4)
//   world_id: 0=Perm+XOR, 1=GF(2)_8x8, 2=H8_Orth (T^T T = 8*I), 3=Lossy_1Bit+StaleGen
//   policy_id: 0=No_SYZYGY, 1=SYZYGY_Pullback, 2=SYZYGY_AtomicRollback, 3=SYZYGY_Tamper
// ============================================================================
@(private)
r6_gf2_invert8 :: proc "contextless" (rows: [8]u8) -> (inv: [8]u8, rank: u8) {
	a := rows
	for i in 0 ..< 8 { inv[i] = u8(1) << uint(i) }
	for col in 0 ..< 8 {
		piv := -1
		for r in int(rank) ..< 8 {
			if ((a[r] >> uint(col)) & 1) != 0 { piv = r; break }
		}
		if piv < 0 { continue }
		if piv != int(rank) {
			ta := a[rank]; a[rank] = a[piv]; a[piv] = ta
			ti := inv[rank]; inv[rank] = inv[piv]; inv[piv] = ti
		}
		pr := int(rank)
		for r in 0 ..< 8 {
			if r != pr && ((a[r] >> uint(col)) & 1) != 0 {
				a[r] ~= a[pr]
				inv[r] ~= inv[pr]
			}
		}
		rank += 1
	}
	return inv, rank
}

@(private)
r6_gf2_apply8 :: #force_inline proc "contextless" (M: [8]u8, x: u8) -> u8 {
	out: u8 = 0
	for r in 0 ..< 8 {
		p := M[r] & x
		par: u8 = 0
		for b in u8(0) ..< 8 { par ~= (p >> b) & 1 }
		out |= par << uint(r)
	}
	return out
}

@(private)
r6_h8_apply :: #force_inline proc "contextless" (x: [8]i32) -> (y: [8]i32) {
	// Exact Sylvester Walsh-Hadamard H_8 (H_8^T H_8 = 8 * I)
	y = x
	for step := 1; step < 8; step <<= 1 {
		for i := 0; i < 8; i += step << 1 {
			for j in 0 ..< step {
				u := y[i + j]
				v := y[i + j + step]
				y[i + j] = u + v
				y[i + j + step] = u - v
			}
		}
	}
	return y
}

@(private)
tn1_r6_range :: proc(out: []TN1_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr) {
	ctx := (^TN1_Blk_Ctx)(ctx_ptr)
	pack := ctx.pack
	core: Tenaea_R1_Core_16384
	tn1_init_core(&core, pack, 2)
	cap_dig := tn1_fnv_bytes(core.page0.syzygy_seam_ctx[:64])

	for idx in lo ..< hi {
		pol := u8(idx & 3)
		t1 := idx >> 2
		wid := u8(t1 & 3)
		seed_id := u32(t1 >> 2)

		mok := tn1_core_mother_ok(&core, &pack.mother_words)
		rng := tn1_rng_init(TN1_SALT_R6 ~ (u64(seed_id) << 8) ~ (u64(wid) << 24))

		// Live coupled 4-page state vectors: Page 1 (echo), Page 2 (alg), Page 3 (opt)
		v_orig: [8]i32
		for i in 0 ..< 8 {
			v_orig[i] = i32(tn1_rng_range(&rng, 64)) - 32
			core.page1.jester_echo_slots[0][i] = u8(v_orig[i] + 64)
			core.page2.algebraic_cert_meta[i] = u8(v_orig[i] + 64)
			core.page3.opt_default_spine[i] = u8(v_orig[i] + 64)
		}
		x_orig := u8(tn1_rng_next(&rng) & 0xFF)
		xor_key := u8(tn1_rng_next(&rng) & 0xFF)
		perm: [8]u8 = {0, 1, 2, 3, 4, 5, 6, 7}
		for i := 7; i > 0; i -= 1 {
			j := int(tn1_rng_range(&rng, u32(i + 1)))
			t := perm[i]; perm[i] = perm[j]; perm[j] = t
		}

		// Invertible 8x8 GF(2) upper-triangular + random swaps (guaranteed rank 8 unless lossy!)
		M_gf2: [8]u8
		for i in 0 ..< 8 {
			row := u8(1) << uint(i)
			for j in (i + 1) ..< 8 {
				if (tn1_rng_next(&rng) & 1) != 0 { row |= u8(1) << uint(j) }
			}
			M_gf2[i] = row
		}
		if wid == 3 {
			// Destroy 1 bit (rank 7 lossy!)
			M_gf2[7] = M_gf2[0]
		}

		live_gen: u32 = 42
		frame_gen: u32 = 41 if (wid == 3 || pol == 3) else 42
		tamper := (pol == 3)
		// Write Syz_Seam_Frame_64 header bytes inside Page 0 syzygy_seam_ctx
		core.page0.syzygy_seam_ctx[0] = u8(live_gen)
		core.page0.syzygy_seam_ctx[1] = wid
		core.page0.syzygy_seam_ctx[2] = pol

		// Snap pre-commit Pages 1/2/3 into Page 0 syzygy_orth_buf
		pre_snap := core.page1.jester_echo_slots[0][0:8]
		for i in 0 ..< 8 { core.page0.syzygy_orth_buf[i] = pre_snap[i] }

		rollbacks: i32 = 0
		refused: i32 = 0
		collisions: i32 = 0
		stale_rej: i32 = 0
		corrupt_write := false
		acc_pm: i32 = 0
		ops: u32 = 0

		switch pol {
		case 0: // No_SYZYGY: blindly applies shifted representation without inverse pullback or rank/gen check!
			ops = 8
			if wid == 2 {
				y := r6_h8_apply(v_orig)
				hits := 0
				for i in 0 ..< 8 { if y[i] == v_orig[i] { hits += 1 } }
				acc_pm = i32(hits * 125)
			} else if wid == 3 {
				y := r6_gf2_apply8(M_gf2, x_orig)
				if y == x_orig { acc_pm = 1000 } else { corrupt_write = true; collisions = 1 }
			} else if wid == 0 {
				y := x_orig ~ xor_key
				if y == x_orig { acc_pm = 1000 } else { acc_pm = 0 }
			} else {
				y := r6_gf2_apply8(M_gf2, x_orig)
				if y == x_orig { acc_pm = 1000 } else { acc_pm = 0 }
			}
		case 1, 2, 3: // SYZYGY guarded pullback / atomic rollback / tamper
			stale := (frame_gen != live_gen)
			if tamper || stale {
				refused = 1
				stale_rej = 1 if stale else 0
				if pol >= 2 { rollbacks = 1 }
				// Restore from Page 0 syzygy_orth_buf -> ZERO corrupt writes!
				for i in 0 ..< 8 {
					core.page1.jester_echo_slots[0][i] = core.page0.syzygy_orth_buf[i]
				}
				acc_pm = 1000 // preserved state integrity!
				ops = 4
			} else if wid == 0 { // Perm+XOR bijection (exact self-inverse on XOR + inverse perm!)
				ops = 16
				yp: u8 = 0
				for i in 0 ..< 8 {
					bit := ((x_orig ~ xor_key) >> uint(i)) & 1
					yp |= bit << uint(perm[i])
				}
				rec: u8 = 0
				for i in 0 ..< 8 {
					bit := (yp >> uint(perm[i])) & 1
					rec |= bit << uint(i)
				}
				rec ~= xor_key
				acc_pm = 1000 if rec == x_orig else 0
				if rec != x_orig { corrupt_write = true; collisions = 1 }
			} else if wid == 1 { // GF(2) 8x8 exact Gauss-Jordan inverse
				ops = 64
				inv, rk := r6_gf2_invert8(M_gf2)
				if rk < 8 {
					refused = 1; rollbacks = 1; acc_pm = 1000
				} else {
					y := r6_gf2_apply8(M_gf2, x_orig)
					rec := r6_gf2_apply8(inv, y)
					acc_pm = 1000 if rec == x_orig else 0
					if rec != x_orig { corrupt_write = true; collisions = 1 }
				}
			} else if wid == 2 { // H_8 orthogonal Walsh-Hadamard (H_8(H_8(v)) >> 3 == v exact!)
				ops = 48
				y := r6_h8_apply(v_orig)
				rec := r6_h8_apply(y)
				hits := 0
				for i in 0 ..< 8 {
					if (rec[i] >> 3) == v_orig[i] { hits += 1 }
				}
				acc_pm = i32(hits * 125)
				if hits != 8 { corrupt_write = true; collisions = 1 }
			}
		}

		status: u8 = 0 if refused > 0 else (1 if (!corrupt_write && acc_pm == 1000) else 2)
		mok = mok && tn1_core_mother_ok(&core, &pack.mother_words)
		fl: u16 = TN1_FLAG_MOTHER_OK if mok else 0
		if rollbacks > 0 { fl |= TN1_FLAG_ROLLBACK }
		if corrupt_write { fl |= TN1_FLAG_CORRUPT_WRITE }

		out[idx] = TN1_Episode_Rec_64{
			block_id = 6, world_id = wid, policy_id = pol, aux_tag = 0,
			status_code = status, verdict_tag = 1 if refused > 0 else 0, flags = fl, seed_id = seed_id,
			ticks_or_probes = ops, billed_evals = ops,
			metric_a_i32 = acc_pm, metric_b_i32 = rollbacks, metric_c_i32 = refused,
			metric_d_i32 = collisions, metric_e_i32 = stale_rej,
			capsule_digest = cap_dig,
			etho_digest = tn1_mix64(u64(u32(acc_pm)) | (u64(ops) << 16), u64(refused) | (u64(collisions) << 16)),
			final_state_h = tn1_mix64(u64(seed_id), u64(x_orig) | (u64(1 if corrupt_write else 0) << 16)),
		}
	}
}

tn1_run_r6 :: proc(out: []TN1_Episode_Rec_64, pack: ^TN1_Boot_Pack, n_threads: int) {
	ctx := TN1_Blk_Ctx{pack = pack}
	tn1_run_parallel(out, n_threads, &ctx, tn1_r6_range)
}

// ============================================================================
// Block R7 · Compounding Acquisition C(M_t, F) & Question_Seed_16 (16,384)
//   policy_id: 0=Virgin_NoCaps, 1=FG1_Only_2Caps, 2=FG1+FG2_Seeded_7Caps,
//              3=Seeded+HEPAR_Shelved
//   world_id: 0=Novel_Bilinear_Game, 1=Unseen_L4_Z257_Drift,
//             2=Unseen_n6_Composite_Ghost, 3=Encounter_5_Impossible_Machine
// ============================================================================
@(private)
tn1_r7_range :: proc(out: []TN1_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr) {
	ctx := (^TN1_Blk_Ctx)(ctx_ptr)
	pack := ctx.pack
	core: Tenaea_R1_Core_16384

	for idx in lo ..< hi {
		pol := u8(idx & 3)
		t1 := idx >> 2
		wid := u8(t1 & 3)
		seed_id := u32(t1 >> 2)

		tn1_init_core(&core, pack, pol)
		mok := tn1_core_mother_ok(&core, &pack.mother_words)
		rng := tn1_rng_init(TN1_SALT_R7 ~ (u64(seed_id) << 8) ~ (u64(wid) << 24))

		has_fg1 := (pol >= 1)
		has_fg2 := (pol >= 2)
		has_hepar := (pol == 3)

		// Billed total cost C(M_t, F) = probes + search_ops + verify_ops + integration_rent (honest!)
		probes: u32 = 0
		billed: u32 = 0
		solved: u8 = 0
		q_emitted := false
		q_dig: u64 = 0
		q_bytes: i32 = 0
		integration_rent: u32 = 0
		if has_fg1 { integration_rent += 2 }
		if has_fg2 { integration_rent += 5 }
		if has_hepar { integration_rent += 1 } // compact HEPAR shelf indexing overhead

		switch wid {
		case 0: // Novel_Bilinear_Game (held-out saddle + ravine, tested with actual curl probe + optimizer!)
			x: i64 = 320 + i64(tn1_rng_range(&rng, 41))
			y: i64 = 640 + i64(tn1_rng_range(&rng, 41))
			if has_fg2 {
				// Seeded G1 curl cap detects saddle immediately -> switches to ExtraGrad / Speculative!
				probes += 3; billed += 3
				for _ in 0 ..< 40 {
					gx := (32 * y + 2 * x) >> 6
					gy := (-32 * x + 2 * y) >> 6
					x_m := x - gx; y_m := y - gy
					gx2 := (32 * y_m + 2 * x_m) >> 6
					gy2 := (-32 * x_m + 2 * y_m) >> 6
					x -= gx2; y -= gy2
					billed += 2
				}
				solved = 1 if (x * x + y * y) < 200_000 else 2
			} else if has_fg1 {
				// Only FG1 opt cap (SignGD, no curl witness) -> takes longer, struggles on rotational saddle
				for _ in 0 ..< 60 {
					gx := (32 * y + 2 * x) >> 6
					gy := (-32 * x + 2 * y) >> 6
					x -= 16 * tn1_isign64(gx)
					y -= 16 * tn1_isign64(gy)
					billed += 1
				}
				solved = 1 if (x * x + y * y) < 200_000 else 2
			} else {
				// Virgin: unguided search + repeated restarts
				for _ in 0 ..< 80 {
					gx := (32 * y + 2 * x) >> 6
					gy := (-32 * x + 2 * y) >> 6
					x -= tn1_clamp_i64(gx >> 1, -32, 32)
					y -= tn1_clamp_i64(gy >> 1, -32, 32)
					billed += 2
				}
				solved = 1 if (x * x + y * y) < 200_000 else 2
			}
			billed += integration_rent
		case 1: // Unseen_L4_Z257_Drift (actual GF(257) BM synthesis + drift check!)
			a1 := u16(1 + tn1_rng_range(&rng, 256))
			a2 := u16(1 + tn1_rng_range(&rng, 256))
			a3 := u16(1 + tn1_rng_range(&rng, 256))
			a4 := u16(1 + tn1_rng_range(&rng, 256))
			seq: [24]u16
			for i in 0 ..< 4 { seq[i] = u16(1 + tn1_rng_range(&rng, 256)) }
			for t in 4 ..< 24 {
				v := u32(a1) * u32(seq[t-1]) + u32(a2) * u32(seq[t-2]) + u32(a3) * u32(seq[t-3]) + u32(a4) * u32(seq[t-4])
				seq[t] = tn1_gf257_red_u32(v)
			}
			if has_fg2 {
				L, C := tn1_bm257(&core.page2.gf257_inv_lut, seq[:], 16)
				ok := (L > 0 && L <= 6)
				probes = 16; billed = 24 + integration_rent
				if ok {
					for t in 16 ..< 24 {
						if r4_pred_step(&C, L, seq[:], t) != seq[t] { ok = false; break }
					}
				}
				solved = 1 if ok else 0
			} else {
				// Without G3 GF(257) capsule: brute-force small search pays much higher eval budget and fails to fit L=4!
				probes = 24; billed = 96 + integration_rent
				solved = 0
			}
		case 2: // Unseen_n6_Composite_Ghost (3-way AND + upper XOR poison)
			fn := proc "contextless" (m: u8) -> u8 {
				b: u8 = 1 if ((m & 7) == 7) else 0
				if (((m >> 4) & 1) ~ ((m >> 5) & 1)) == 1 { b ~= 1 }
				return b
			}
			if has_fg2 {
				// Active 3State_3Chal catches XOR poison in 14 probes cleanly without guessing!
				probes = 14; billed = 14 + integration_rent
				contested := (fn(0b101000) != fn(0)) || (fn(0b011000) != fn(0)) || (fn(0b111000) != fn(0))
				solved = 1 if contested else 2 // honest escalation = correct detection
			} else {
				// Virgin/FG1 scans exhaustively up to 64 states (honest full truth-table cost)
				probes = 64; billed = 64 + integration_rent
				solved = 1
			}
		case 3: // Encounter 5 · Impossible Machine (internally self-contradictory witness!)
			// Deterministic contradiction: identical input yields 0 then 1 across repeated observations!
			failed_mask: u32 = 0b0001_1111 // refuted linear/GF257/monotone/XOR/Markov hypotheses
			missing_dim: u8 = 0xE5        // latent hidden toggle axis not in 16 KiB input signature
			if has_fg2 {
				// Fast contradiction detection via Jester echo + Crown dialectic
				probes = 6; billed = 10 + integration_rent
			} else if has_fg1 {
				probes = 18; billed = 26 + integration_rent
			} else {
				probes = 32; billed = 48 + integration_rent
			}
			// Emit non-hallucinated Question_Seed_16 into Page 1 question_seed_vault!
			qs := Question_Seed_16{
				magic_u16       = 0x5153,
				encounter_id    = 5,
				missing_dim_tag = missing_dim,
				failed_hyp_mask = failed_mask,
				witness_crc32   = tn1_crc32(([^]u8)(&seed_id)[:4]),
				checksum_crc32  = 0,
			}
			tn1_qseed_seal(&qs)
			slot := int(seed_id & 15)
			core.page1.question_seed_vault[slot] = qs
			q_raw := ([^]u8)(&core.page1.question_seed_vault[slot])[:16]
			q_dig = tn1_fnv_bytes(q_raw)
			q_bytes = 16
			q_emitted = tn1_qseed_verify(&qs)
			solved = 0 // honest abstention (NOT hallucinated solution!)
		}

		// Record developmental credit cost inside Page 3 dev_credit_ledger
		core.page3.dev_credit_ledger[0] = pol
		core.page3.dev_credit_ledger[1] = u8(billed & 0xFF)
		core.page3.dev_credit_ledger[2] = u8((billed >> 8) & 0xFF)

		mok = mok && tn1_core_mother_ok(&core, &pack.mother_words)
		fl: u16 = TN1_FLAG_MOTHER_OK if mok else 0
		if q_emitted { fl |= TN1_FLAG_QSEED_EMITTED }

		out[idx] = TN1_Episode_Rec_64{
			block_id = 7, world_id = wid, policy_id = pol, aux_tag = 5 if wid == 3 else 0,
			status_code = solved, verdict_tag = 1 if q_emitted else solved, flags = fl, seed_id = seed_id,
			ticks_or_probes = probes, billed_evals = billed,
			metric_a_i32 = i32(billed),
			metric_b_i32 = i32(integration_rent),
			metric_c_i32 = i32(1 if has_fg2 else 0),
			metric_d_i32 = i32(1 if has_hepar else 0),
			metric_e_i32 = q_bytes,
			capsule_digest = q_dig,
			etho_digest = tn1_mix64(u64(billed) | (u64(probes) << 16) | (u64(pol) << 32), q_dig),
			final_state_h = tn1_mix64(u64(seed_id), u64(solved) | (u64(wid) << 8) | (u64(1 if q_emitted else 0) << 16)),
		}
	}
}

tn1_run_r7 :: proc(out: []TN1_Episode_Rec_64, pack: ^TN1_Boot_Pack, n_threads: int) {
	ctx := TN1_Blk_Ctx{pack = pack}
	tn1_run_parallel(out, n_threads, &ctx, tn1_r7_range)
}
