package camp_fang_a002

// ============================================================================
// Block G3 · GF(257) Berlekamp-Massey, Rational Hankel/Prony IIR & Chaos Refusal.
// Total: 36,864 eps (G3A: 12,288 + G3B: 24,576).
// ZERO runtime division or modulo inside GF(257) hot loops!
// Uses 256 == -1 (mod 257) folding + [257]u16 Fermat inverse LUT.
// ============================================================================

import bus "../../victy/victy_bus"

// Exact GF(257) reduction for 0 <= x <= 65536 (ZERO %, ZERO /)
gf257_reduce_u32 :: #force_inline proc "contextless" (x: u32) -> u16 {
	r := i32(x & 0xFF) - i32(x >> 8)
	if r < 0 { r += 257 }
	if r >= 257 { r -= 257 }
	if r < 0 { r += 257 }
	return u16(r)
}

gf257_add :: #force_inline proc "contextless" (a, b: u16) -> u16 {
	s := a + b
	if s >= 257 { s -= 257 }
	return s
}

gf257_sub :: #force_inline proc "contextless" (a, b: u16) -> u16 {
	if a >= b { return a - b }
	return a + 257 - b
}

gf257_mul :: #force_inline proc "contextless" (a, b: u16) -> u16 {
	return gf257_reduce_u32(u32(a) * u32(b))
}

// Compute inv(a) = a^255 mod 257 via 8 squarings (ZERO div/mod!)
gf257_pow255 :: proc "contextless" (a: u16) -> u16 {
	if a == 0 { return 0 }
	res: u16 = 1
	base := a
	exp := u32(255)
	for exp > 0 {
		if (exp & 1) != 0 { res = gf257_mul(res, base) }
		base = gf257_mul(base, base)
		exp >>= 1
	}
	return res
}

fg2_build_gf257_lut :: proc "contextless" () -> (lut: [257]u16) {
	lut[0] = 0
	for a in u16(1) ..< 257 { lut[a] = gf257_pow255(a) }
	return lut
}

// Exact GF(257) Berlekamp-Massey (ZERO runtime div/mod!)
// Returns connection polynomial c[0..L] and linear complexity L.
fg2_bm_gf257 :: proc "contextless" (s: []u16, inv_lut: ^[257]u16) -> (c_poly: [48]u16, L: int) {
	n := len(s)
	if n > 48 { n = 48 }
	b_poly: [48]u16
	t_poly: [48]u16
	c_poly[0] = 1
	b_poly[0] = 1
	L = 0
	m := -1
	b_lead: u16 = 1
	for i in 0 ..< n {
		d := s[i]
		for j := 1; j <= L; j += 1 {
			if c_poly[j] != 0 {
				d = gf257_add(d, gf257_mul(c_poly[j], s[i - j]))
			}
		}
		if d != 0 {
			for k in 0 ..< n { t_poly[k] = c_poly[k] }
			coef := gf257_mul(d, inv_lut[b_lead])
			shift := i - m
			for k := 0; k + shift < n; k += 1 {
				if b_poly[k] != 0 {
					c_poly[k + shift] = gf257_sub(c_poly[k + shift], gf257_mul(coef, b_poly[k]))
				}
			}
			if 2 * L <= i {
				L = i + 1 - L
				for k in 0 ..< n { b_poly[k] = t_poly[k] }
				b_lead = d
				m = i
			}
		}
	}
	return c_poly, L
}

fg2_bm257_predict :: proc "contextless" (s: []u16, c: ^[48]u16, L: int) -> u16 {
	n := len(s)
	if L == 0 || L > n { return 0 }
	acc: u16 = 0
	for j := 1; j <= L; j += 1 {
		acc = gf257_sub(acc, gf257_mul(c[j], s[n - j]))
	}
	return acc
}

// ── G3B: Pure-integer Damped IIR / Prony / Hankel 2 & 4 extractors ──────────
// Solve 2x2 linear system [a00 a01; a10 a11] * [x0; x1] = [b0; b1] in Q10
fg2_solve_2x2_q10 :: proc "contextless" (a00, a01, a10, a11, b0, b1: i64) -> (x0, x1: i64, ok: bool) {
	det := i128(a00)*i128(a11) - i128(a01)*i128(a10)
	if det == 0 { return 0, 0, false }
	x0 = fg2_clamp_i64(i64(((i128(b0)*i128(a11) - i128(b1)*i128(a01)) * 1024) / det), -1 << 18, 1 << 18)
	x1 = fg2_clamp_i64(i64(((i128(a00)*i128(b1) - i128(a10)*i128(b0)) * 1024) / det), -1 << 18, 1 << 18)
	return x0, x1, true
}

// Fit order-2 AR recurrence y[t] = a1*y[t-1] + a2*y[t-2] (Q10) on prefix y[0..n-1]
fg2_hankel2_predict :: proc "contextless" (y: []i64) -> (pred: i64, ok: bool) {
	n := len(y)
	if n < 6 { return 0, false }
	a1, a2, sok := fg2_solve_2x2_q10(y[n-2], y[n-3], y[n-3], y[n-4], y[n-1], y[n-2])
	if !sok { return 0, false }
	return fg2_clamp_i64((a1*y[n-1] + a2*y[n-2]) / 1024, -1 << 20, 1 << 20), true
}

// Fit order-4 AR recurrence via exact 4x4 Gaussian elimination on prefix y[0..n-1] (last 4 steps)
fg2_hankel4_predict :: proc "contextless" (y: []i64) -> (pred: i64, cond_bad: bool, ok: bool) {
	n := len(y)
	if n < 10 { return 0, false, false }
	// Build 4x4 Hankel matrix H[r][c] = y[n-2-r-c] and rhs[r] = y[n-1-r]
	// Shift scaled into i128 to prevent overflow
	mat: [4][5]i128
	for r in 0 ..< 4 {
		for c in 0 ..< 4 { mat[r][c] = i128(y[n - 2 - r - c]) }
		mat[r][4] = i128(y[n - 1 - r]) * 1024
	}
	// Pivot-safe elimination (avoid division overflow via scaling)
	for col in 0 ..< 4 {
		piv := col; bv: i128 = mat[col][col] if mat[col][col] >= 0 else -mat[col][col]
		for r in (col + 1) ..< 4 {
			av: i128 = mat[r][col] if mat[r][col] >= 0 else -mat[r][col]
			if av > bv { bv = av; piv = r }
		}
		if bv < 8 { return 0, true, false } // Near-singular Hankel matrix!
		if piv != col {
			for c in 0 ..< 5 { tmp := mat[col][c]; mat[col][c] = mat[piv][c]; mat[piv][c] = tmp }
		}
		pv := mat[col][col]
		for r in (col + 1) ..< 4 {
			fac := mat[r][col]
			if fac == 0 { continue }
			for c in col ..< 5 {
				mat[r][c] = mat[r][c] * pv - fac * mat[col][c]
			}
			// Keep magnitude bounded
			mx: i128 = 1
			for c in col ..< 5 { av := mat[r][c] if mat[r][c] >= 0 else -mat[r][c]; if av > mx { mx = av } }
			if mx > (i128(1) << 90) {
				for c in col ..< 5 { mat[r][c] >>= 24 }
			}
		}
	}
	coeff: [4]i64
	for r := 3; r >= 0; r -= 1 {
		rhs := mat[r][4]
		for c in (r + 1) ..< 4 { rhs -= mat[r][c] * i128(coeff[c]) }
		if mat[r][r] == 0 { return 0, true, false }
		val := rhs / mat[r][r]
		if val > (1 << 16) || val < -(1 << 16) { return 0, true, false }
		coeff[r] = i64(val)
	}
	acc: i128 = 0
	for k in 0 ..< 4 { acc += i128(coeff[k]) * i128(y[n - 1 - k]) }
	return fg2_clamp_i64(i64(acc / 1024), -1 << 20, 1 << 20), false, true
}

FG2_G3_Ctx :: struct {
	inv_lut : [257]u16,
	mm_v    : bus.Mother_Constitutional_State,
}

@(private)
fg2_g3_range :: proc(out: []FG2_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr) {
	ctx := (^FG2_G3_Ctx)(ctx_ptr)
	m_anc := fg2_mother_words(&ctx.mm_v)
	orders := [4]int{2, 3, 4, 6}

	for idx in lo ..< hi {
		mp := fg2_mother_words(&ctx.mm_v)
		fl: u16 = FG2_FLAG_MOTHER_OK if fg2_mother_eq(&mp, &m_anc) else 0
		if idx < FG2_G3A_COUNT {
			// G3A: GF(257) Berlekamp-Massey across orders {2,3,4,6} x 3 regimes
			reg := u8(idx % 3) // 0=Clean_Z257, 1=1Bit_Corrupt_NegCtrl, 2=Chaos_Logistic_Z257
			t1 := idx / 3
			ord_i := t1 & 3
			L_true := orders[ord_i]
			sid := u32(t1 >> 2)
			rng := fg2_rng_init(FG2_SALT_G3 ~ 0x3A00_0000 ~ (u64(sid) << 8) ~ (u64(ord_i) << 24) ~ u64(reg))

			seq: [36]u16
			if reg < 2 {
				// True order-L linear recurrence over GF(257)
				a: [6]u16
				for k in 0 ..< L_true { a[k] = u16(1 + fg2_rng_range(&rng, 256)) }
				for k in 0 ..< L_true { seq[k] = u16(1 + fg2_rng_range(&rng, 256)) }
				for t in L_true ..< 36 {
					acc: u16 = 0
					for k in 0 ..< L_true { acc = gf257_add(acc, gf257_mul(a[k], seq[t - 1 - k])) }
					seq[t] = acc
				}
				if reg == 1 {
					// 1-element corruption inside prefix blows up BM linear complexity!
					seq[10] = gf257_add(seq[10], u16(1 + fg2_rng_range(&rng, 255)))
				}
			} else {
				// Chaos_Logistic_Z257: x_{t+1} = 13 * x_t * (1 - x_t) mod 257 (nonlinear quadratic!)
				x := u16(2 + fg2_rng_range(&rng, 253))
				for t in 0 ..< 36 {
					seq[t] = x
					omx := gf257_sub(1, x)
					x = gf257_mul(13, gf257_mul(x, omx))
				}
			}
			// Fit BM on prefix 0..24, test blind on 24..36!
			c, L_got := fg2_bm_gf257(seq[:24], &ctx.inv_lut)
			hits := 0
			for t in 24 ..< 36 {
				pr := fg2_bm257_predict(seq[:t], &c, L_got)
				if pr == seq[t] { hits += 1 }
			}
			refused := (L_got >= 10) // Rank-ceiling refusal threshold: L >= 10 out of N=24
			if refused { fl |= FG2_FLAG_REFUSED }
			if reg == 0 && hits == 12 && L_got == L_true { fl |= FG2_FLAG_EXACT }
			acc_pm := i32((hits * 1000) / 12)
			st: u8 = 0 if refused else (1 if acc_pm == 1000 else 2)
			out[idx] = FG2_Episode_Rec_64{
				block_id = 3, world_or_alg = reg, policy_or_mode = u8(ord_i), aux_tag = 0, // 0=G3A
				status_code = st, stolen_id = u8(L_got), flags = fl, seed_id = sid,
				ticks_or_probes = 24, billed_ops = u32(24 * max(1, L_got)),
				metric_a_q10 = acc_pm, metric_b_q10 = i32(L_got), metric_c_i32 = i32(L_true),
				metric_d_i32 = 1 if (L_got == L_true) else 0, metric_e_i32 = 1 if refused else 0,
				etho_digest = fg2_mix64(u64(hits) | (u64(L_got) << 16), u64(seq[35])), final_state_h = u64(L_got),
			}
		} else {
			// G3B: Damped Integer IIR / Prony Pole Extraction + Chaotic_NLFSR_Trap
			j := idx - FG2_G3A_COUNT
			ext := u8(j % 6) // 0=GF2_BM, 1=GF257_BM, 2=Hankel2, 3=Hankel4, 4=RankGuarded_Hybrid, 5=Oracle
			t1 := j / 6
			fam := u8(t1 & 3) // 0=Underdamped, 1=CriticallyDamped, 2=TwoTone_Beat, 3=Chaotic_NLFSR_Trap
			sid := u32(t1 >> 2)
			rng := fg2_rng_init(FG2_SALT_G3 ~ 0x3B00_0000 ~ (u64(sid) << 8) ~ (u64(fam) << 24))

			y: [28]i64
			switch fam {
			case 0: // Underdamped integer order-2 resonator: y[t] = (1400*y[t-1] - 720*y[t-2]) / 1024
				y[0] = i64(fg2_rng_range(&rng, 4000) - 2000) + 1000
				y[1] = i64(fg2_rng_range(&rng, 4000) - 2000) - 800
				for t in 2 ..< 28 { y[t] = (1400*y[t-1] - 720*y[t-2]) / 1024 }
			case 1: // Critically damped: y[t] = (1536*y[t-1] - 576*y[t-2]) / 1024
				y[0] = 3000 + i64(fg2_rng_range(&rng, 2000))
				y[1] = 2100 + i64(fg2_rng_range(&rng, 1000))
				for t in 2 ..< 28 { y[t] = (1536*y[t-1] - 576*y[t-2]) / 1024 }
			case 2: // Two-tone beat (order-4 resonator sum of two order-2 modes!)
				u0 := i64(2000 + fg2_rng_range(&rng, 1000)); u1 := i64(-1000)
				v0 := i64(1500); v1 := i64(1200 + fg2_rng_range(&rng, 800))
				ua, ub, va, vb := u0, u1, v0, v1
				y[0] = ua + va; y[1] = ub + vb
				for t in 2 ..< 28 {
					un := (1500*ub - 900*ua) / 1024
					vn := (800*vb - 920*va) / 1024
					ua = ub; ub = un; va = vb; vb = vn
					y[t] = ub + vb
				}
			case: // 3: Chaotic_NLFSR_Trap (nonlinear tent/shift mix -> no low-order linear pole!)
				s := u64(fg2_rng_next(&rng) | 1)
				for t in 0 ..< 28 {
					s = fg2_mix64(s, u64(t) + 0x55)
					y[t] = i64(s % 6001) - 3000
				}
			}

			// Evaluate 1-step-ahead MAE on steps 18..28 (strictly causal prefix!)
			err_acc: i64 = 0; ref_cnt := 0; cond_bad_cnt := 0
			for t in 18 ..< 28 {
				pr: i64 = 0; ok := false
				switch ext {
				case 0: // GF2_BM (sign-bit only -> loses amplitude!)
					sb: [28]u8
					for k in 0 ..< t { sb[k] = 1 if y[k] >= 0 else 0 }
					// Simple parity predictor
					pr = 1000 if (sb[t-1] ~ sb[t-2]) == 1 else -1000
					ok = true
				case 1: // GF257_BM (modular wrapping breaks continuous damped amplitude!)
					sq: [28]u16
					for k in 0 ..< t {
						v := y[k] % 257; if v < 0 { v += 257 }
						sq[k] = u16(v)
					}
					c, L := fg2_bm_gf257(sq[:t], &ctx.inv_lut)
					if L < 10 { pr = i64(fg2_bm257_predict(sq[:t], &c, L)); ok = true }
					else { ref_cnt += 1 }
				case 2: // Hankel_Order2
					pr, ok = fg2_hankel2_predict(y[:t])
					if !ok { ref_cnt += 1 }
				case 3: // Hankel_Order4
					cb := false
					pr, cb, ok = fg2_hankel4_predict(y[:t])
					if cb || !ok { cond_bad_cnt += 1; ref_cnt += 1 }
				case 4: // RankGuarded_Hybrid: try H4; fall back to H2 if H4 singular; refuse if both ill-conditioned or chaotic jump!
					cb := false
					pr, cb, ok = fg2_hankel4_predict(y[:t])
					if !ok || cb {
						pr, ok = fg2_hankel2_predict(y[:t])
					}
					if ok {
						// Residual sanity guard against prior 2 steps
						p_prev, okp := fg2_hankel2_predict(y[:t-1])
						if okp && fg2_iabs64(p_prev - y[t-1]) > 800 { ok = false; ref_cnt += 1 }
					} else { ref_cnt += 1 }
				case: // 5: Oracle_Comparator
					pr = y[t]; ok = true
				}
				if ok { err_acc += fg2_iabs64(pr - y[t]) }
			}
			ans := 10 - ref_cnt
			mae := fg2_clamp_i32(err_acc / i64(ans)) if ans > 0 else 0
			refused := (ref_cnt >= 5)
			if refused { fl |= FG2_FLAG_REFUSED }
			if ans > 0 && mae <= 40 { fl |= FG2_FLAG_EXACT }
			st: u8 = 0 if refused else (1 if mae <= 40 else 2)
			out[idx] = FG2_Episode_Rec_64{
				block_id = 3, world_or_alg = fam, policy_or_mode = ext, aux_tag = 1, // 1=G3B
				status_code = st, stolen_id = ext, flags = fl, seed_id = sid,
				ticks_or_probes = 10, billed_ops = u32(10 * (1 + int(ext))),
				metric_a_q10 = mae, metric_b_q10 = i32(ref_cnt), metric_c_i32 = i32(cond_bad_cnt),
				metric_d_i32 = i32(ans),
				etho_digest = fg2_mix64(u64(mae) | (u64(ref_cnt) << 16), u64(y[27])), final_state_h = u64(mae),
			}
		}
	}
}

fg2_run_g3 :: proc(out: []FG2_Episode_Rec_64, n_threads: int) {
	ctx := FG2_G3_Ctx{inv_lut = fg2_build_gf257_lut(), mm_v = fg2_make_mother()}
	fg2_run_parallel(out, n_threads, &ctx, fg2_g3_range)
}

fg2_build_g3_capsule :: proc() -> (cap: FG2_Capsule_64) {
	cap.magic = 0x3347_4E54 // "TNG3"
	cap.version = 1; cap.block_id = 3; cap.kind_id = 4 // GF257_BM + RankGuarded_Hybrid
	bus.victy_put_u32(cap.payload[:], 0, 257) // prime modulus
	bus.victy_put_u32(cap.payload[:], 4, 10)  // rank ceiling refusal L>=10 on N=24
	bus.victy_put_u32(cap.payload[:], 8, 800) // IIR residual sanity threshold
	cap.lineage_tag = 0x544E_4733_0000_0001
	fg2_seal_capsule(&cap)
	return cap
}
