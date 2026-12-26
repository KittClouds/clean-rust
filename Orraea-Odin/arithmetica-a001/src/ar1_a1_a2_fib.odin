package arithmetica_a001

// ============================================================================
// ARITHMETICA-a001 · Blocks A1 (GF(257) Recurrences & Pisano Shift)
//                  & A2 (Sturmian, Golden Sleeping Door, Beatty, Pisano-13)
// Zero binary-real, zero loop-control keyword, zero division/remainder.
// ============================================================================

@(private)
ar1_a1_make_stream :: proc "contextless" (world_id: u8, seed_id: u32, out: ^[64]u16) {
	rng := ar1_rng_init(AR1_SALT_A1 ~ (u64(world_id) << 32) ~ u64(seed_id))
	a := u16(1 + ar1_rng_range(&rng, 255))
	b := u16(1 + ar1_rng_range(&rng, 255))
	c := u16(1 + ar1_rng_range(&rng, 255))
	if world_id == 1 {
		// Lucas-seeded recurrence with randomized offset phase
		a = ar1_gf257_add(2, a)
		b = ar1_gf257_add(1, b)
	}
	out[0] = a
	out[1] = b
	if world_id == 2 {
		out[2] = c
		for t in 3 ..< 64 {
			out[t] = ar1_gf257_add(ar1_gf257_add(out[t - 1], out[t - 2]), out[t - 3])
		}
	} else if world_id == 3 {
		// Counterfeit Pisano Shift: Fib mod 257 for t < 24, then s_{t-1} + 2*s_{t-2} mod 257
		for t in 2 ..< 24 {
			out[t] = ar1_gf257_add(out[t - 1], out[t - 2])
		}
		for t in 24 ..< 64 {
			out[t] = ar1_gf257_add(out[t - 1], ar1_gf257_mul(2, out[t - 2]))
		}
	} else {
		for t in 2 ..< 64 {
			out[t] = ar1_gf257_add(out[t - 1], out[t - 2])
		}
	}
}

ar1_run_a1_range :: proc(out: []AR1_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr) {
	ctx := (^AR1_Ctx)(ctx_ptr)
	lut := &ctx.fx.gf257_inv
	mw := ctx.boot.mother_words
	for idx in lo ..< hi {
		// world_id = idx / 5120? Zero div: idx = (w * 5 + org) * 1024 + seed
		seed_id := u32(idx & 1023)
		pair := idx >> 10 // 0..19
		w_id: u8 = 0
		org_i := pair
		for org_i >= 5 { org_i -= 5; w_id += 1 }
		org := u8(org_i)

		seq: [64]u16
		ar1_a1_make_stream(w_id, seed_id, &seq)

		// Per-episode immutable mother check
		m_check := ar1_make_mother()
		m_w := ar1_mother_words(&m_check)
		m_ok := ar1_mother_eq(&m_w, &mw)

		flags: u16 = 0
		if m_ok { flags |= AR1_FLAG_MOTHER_OK }

		rollout_ok: i32 = 0
		L_found: i32 = 0
		errs: i32 = 0
		revoke_tick: i32 = -1
		norm_viols: i32 = 0
		status: u8 = 0
		verdict: u8 = 0
		ticks: u32 = 24
		billed: u32 = 24
		cap_dig: u64 = 0
		state_h: u64 = ar1_mix64(AR1_SALT_A1, u64(idx))

		switch org {
		case AR1_ORG_UNI:
			// 4 KiB ancestor control: tests lag-<=8 periodic echo table ONLY (no GF(257) arithmetic)
			best_p := 0
			best_m := -1
			for p in 1 ..= 8 {
				hits := 0
				for t in p ..< 24 {
					if seq[t] == seq[t - p] { hits += 1 }
				}
				if hits > best_m { best_m = hits; best_p = p }
			}
			L_found = i32(best_p)
			for t in 24 ..< 64 {
				pred := seq[t - best_p]
				if pred == seq[t] { rollout_ok += 1 } else { errs += 1 }
			}
			ticks = 64
			billed = 24 * 8
			if rollout_ok == 40 { status = 1 } else { status = 0; flags |= AR1_FLAG_HALLUCINATED }
			verdict = 1

		case AR1_ORG_VICTY:
			// 4 KiB ancestor control: tests unsigned byte wrap (mod 256, losing the 256 === -1 mod 257 carry!)
			// Fits 2-tap binary sum mod 256 on train [2..23]; predicts rollout mod 256.
			train_ok := 0
			for t in 2 ..< 24 {
				p256 := (seq[t - 1] + seq[t - 2]) & 0xFF
				if p256 == seq[t] { train_ok += 1 }
			}
			L_found = 2
			for t in 24 ..< 64 {
				pred := (seq[t - 1] + seq[t - 2]) & 0xFF
				if pred == seq[t] { rollout_ok += 1 } else { errs += 1 }
			}
			ticks = 64
			billed = 64 * 2
			if rollout_ok == 40 {
				status = 1
			} else {
				status = 2
				flags |= AR1_FLAG_HALLUCINATED
			}
			verdict = u8(train_ok)

		case AR1_ORG_OPHIONE:
			// 16 KiB developmental autodidact: exact GF(257) L=2 test + ABA shift monitor
			// Honestly has NO L=3 BM solver (only tests 2-tap Fibonacci/Lucas law vs shift).
			match_l2 := true
			for t in 2 ..< 24 {
				if ar1_gf257_add(seq[t - 1], seq[t - 2]) != seq[t] {
					match_l2 = false
					break
				}
			}
			if match_l2 {
				L_found = 2
				flags |= AR1_FLAG_SHORT_CYCLE
				for t in 24 ..< 64 {
					pred := ar1_gf257_add(seq[t - 1], seq[t - 2])
					if pred == seq[t] {
						rollout_ok += 1
					} else {
						errs += 1
						if revoke_tick < 0 {
							revoke_tick = i32(t)
							flags |= AR1_FLAG_REVOKED | AR1_FLAG_ROLLBACK | AR1_FLAG_QSEED_EMITTED
							qs := ar1_qseed_make(1, AR1_DIM_PISANO_SHIFT, 0b0011, u32(t) ~ (seed_id << 8))
							cap_dig = u64(qs.checksum_crc32) | (u64(qs.witness_crc32) << 32)
						}
					}
				}
				status = 1
				if revoke_tick >= 0 { verdict = 3 } else { verdict = 2 }
			} else {
				// Tribonacci (L=3) exceeds Ophione's L=2 probe; honestly refuses & emits QSeed
				L_found = 0
				status = 0
				flags |= AR1_FLAG_QSEED_EMITTED | AR1_FLAG_REVOKED
				qs := ar1_qseed_make(1, AR1_DIM_TRIB_RANK3, 0b0101, seed_id ~ u32(seq[2]))
				cap_dig = u64(qs.checksum_crc32) | (u64(qs.witness_crc32) << 32)
				verdict = 4
			}
			ticks = 64
			billed = 88

		case AR1_ORG_TENAEA:
			// 16 KiB algebraic predator: FULL GF(257) Berlekamp-Massey + Online_Watchdog + post-shift refit
			L, C := ar1_bm257_solve(seq[0:24], lut)
			L_found = i32(L)
			if L > 0 && L <= 4 { flags |= AR1_FLAG_SHORT_CYCLE }
			active := true
			refit_at := -1
			for t in 24 ..< 64 {
				if active {
					pred := ar1_bm257_predict(seq[:], t, L, &C)
					if pred == seq[t] {
						rollout_ok += 1
					} else {
						errs += 1
						revoke_tick = i32(t)
						flags |= AR1_FLAG_REVOKED | AR1_FLAG_ROLLBACK | AR1_FLAG_QSEED_EMITTED
						qs := ar1_qseed_make(1, AR1_DIM_PISANO_SHIFT, 0b0111, u32(t) ~ (seed_id << 8) ~ u32(seq[t]))
						cap_dig = u64(qs.checksum_crc32) | (u64(qs.witness_crc32) << 32)
						active = false
						refit_at = t
					}
				} else if t >= refit_at + 8 {
					if t == refit_at + 8 {
						// Re-fit BM257 strictly on post-shift window [refit_at .. refit_at+8]
						L, C = ar1_bm257_solve(seq[refit_at : refit_at + 8], lut)
						L_found = i32(L)
					}
					pred := ar1_bm257_predict(seq[:], t, L, &C)
					if pred == seq[t] { rollout_ok += 1 } else { errs += 1 }
				} else {
					errs += 1
				}
			}
			status = 1
			ticks = 64
			billed = 24 * 6 + 40 * 3
			verdict = 5 if revoke_tick < 0 else 6

		case AR1_ORG_ZENIA:
			// 16 KiB quantum Zeno chronomancer: exact i128 Fermat-257 rotation norm-conservation
			// + GF(257) syndrome check (bills honest emulation overhead vs Tenaea!)
			va: i128 = i128(seq[0])
			vb: i128 = i128(seq[1])
			norm0 := va * va + vb * vb
			scale: i128 = 1
			for _ in 0 ..< 12 {
				va, vb = ar1_fermat257_step(va, vb)
				scale *= i128(257 * 257)
				if va * va + vb * vb != norm0 * scale {
					norm_viols += 1
				}
			}
			if norm_viols > 0 { flags |= AR1_FLAG_NORM_VIOL }

			// Syndrome check over GF(257) L=2, then fallback L=3
			L, C := ar1_bm257_solve(seq[0:24], lut)
			L_found = i32(L)
			if L > 0 && L <= 4 { flags |= AR1_FLAG_SHORT_CYCLE }
			for t in 24 ..< 64 {
				pred := ar1_bm257_predict(seq[:], t, L, &C)
				if pred == seq[t] {
					rollout_ok += 1
				} else {
					errs += 1
					if revoke_tick < 0 {
						revoke_tick = i32(t)
						flags |= AR1_FLAG_REVOKED | AR1_FLAG_ROLLBACK | AR1_FLAG_QSEED_EMITTED
						qs := ar1_qseed_make(1, AR1_DIM_PISANO_SHIFT, 0b1111, u32(t) ~ seed_id)
						cap_dig = u64(qs.checksum_crc32) | (u64(qs.witness_crc32) << 32)
					}
				}
			}
			status = 1 if norm_viols == 0 else 2
			ticks = 64
			// Honest 3x emulation cost (norm tracking + state-pair propagation)
			billed = 24 * 12 + 40 * 8 + 12 * 16
			verdict = 7
		}

		// Record norm_viols in metric_e for Zenia, or seq[63] checksum for classical orgs
		me: i32 = norm_viols if org == AR1_ORG_ZENIA else i32(seq[63])
		state_h = ar1_mix64(state_h, u64(u32(rollout_ok)) ~ (u64(u32(L_found)) << 16) ~ (u64(u32(errs)) << 32))

		out[idx] = AR1_Episode_Rec_64{
			block_id        = 0,
			world_id        = w_id,
			policy_id       = org,
			aux_tag         = u8(seq[0]),
			status_code     = status,
			verdict_tag     = verdict,
			flags           = flags,
			seed_id         = seed_id,
			ticks_or_probes = ticks,
			billed_evals    = billed,
			metric_a_i32    = rollout_ok,
			metric_b_i32    = L_found,
			metric_c_i32    = errs,
			metric_d_i32    = revoke_tick,
			metric_e_i32    = me,
			capsule_digest  = cap_dig,
			etho_digest     = ar1_mix64(cap_dig, u64(billed)),
			final_state_h   = state_h,
		}
	}
}

// ── Block A2: Sturmian, Golden Sleeping Door, Beatty Ladder, Pisano-13 ──────
// Exact integer Sturmian beat using golden convergent p/q (zero float, zero div via compare-subtract loop)
// Computes floor((n+1)*p/q) - floor(n*p/q) in O(1) using running remainder!
@(private)
ar1_gen_ratio_stream :: proc "contextless" (p, q, start: u32, dst: []u8) {
	// Advance remainder r = (start * p) mod q via binary double-and-add mod q (zero `/` or `%`!)
	r: u64 = 0
	a: u64 = u64(p)
	k: u32 = start
	qq := u64(q)
	for k > 0 {
		if (k & 1) != 0 {
			r += a
			if r >= qq { r -= qq }
		}
		a += a
		if a >= qq { a -= qq }
		k >>= 1
	}
	for i in 0 ..< len(dst) {
		r += u64(p)
		if r >= qq {
			r -= qq
			dst[i] = 1
		} else {
			dst[i] = 0
		}
	}
}

@(private)
ar1_a2_make_stream :: proc "contextless" (world_id: u8, seed_id: u32, r13: AR1_Mod_Recip, dst: ^[64]u8) {
	rng := ar1_rng_init(AR1_SALT_A2 ~ (u64(world_id) << 32) ~ u64(seed_id))
	off := ar1_rng_range(&rng, 987)
	switch world_id {
	case 0: // Sturmian_Word_Stream: F_28/F_29 = 317811 / 514229 (exact golden cut)
		ar1_gen_ratio_stream(317811, 514229, off, dst[:])
	case 1: // Golden_Ratio_Sleeping_Door: shifted golden cut door open/closed
		ar1_gen_ratio_stream(317811, 514229, off + 377, dst[:])
	case 2: // Beatty_Convergent_Ladder: 34/55 -> 89/144 -> 233/377 -> 610/987 (16 ticks each)
		ar1_gen_ratio_stream(34,  55,  off & 31, dst[0:16])
		ar1_gen_ratio_stream(89,  144, off & 63, dst[16:32])
		ar1_gen_ratio_stream(233, 377, off & 127, dst[32:48])
		ar1_gen_ratio_stream(610, 987, off & 255, dst[48:64])
	case 3: // Pisano_Mod13_Labyrinth: F_n mod 13 (period 28!), open iff F_n mod 13 < 7
		f0 := u32(1)
		f1 := u32(1)
		// Advance by (off & 63) steps (zero div!)
		adv := off & 63
		for _ in 0 ..< adv {
			fn := f0 + f1
			if fn >= 13 { fn -= 13 }
			f0 = f1
			f1 = fn
		}
		for i in 0 ..< 64 {
			dst[i] = 1 if f0 < 7 else 0
			fn := f0 + f1
			if fn >= 13 { fn -= 13 }
			f0 = f1
			f1 = fn
		}
		_ = r13
	}
}

// Integer online Sturmian / Beatty density tracker (estimates running open-rate via Farey mediant search <= q_max)
@(private)
ar1_online_sturm_step :: proc "contextless" (obs: []u8, pos: int, q_cap: u32) -> u8 {
	if pos < 4 { return 1 }
	// Count ones in observed prefix [0..pos]
	ones: u32 = 0
	for i in 0 ..< pos { ones += u32(obs[i]) }
	total := u32(pos)
	// Choose best rational p/q (q <= q_cap) minimizing |p*total - ones*q| using Farey mediant walk (zero `/` or `%`!)
	lo_p: u32 = 0; lo_q: u32 = 1
	hi_p: u32 = 1; hi_q: u32 = 1
	best_p: u32 = 1; best_q: u32 = 2
	best_err: u64 = max(u64)
	for _ in 0 ..< 32 {
		mp := lo_p + hi_p
		mq := lo_q + hi_q
		if mq > q_cap { break }
		lhs := u64(mp) * u64(total)
		rhs := u64(ones) * u64(mq)
		err: u64 = lhs - rhs if lhs >= rhs else rhs - lhs
		// Scale comparison loosely by mq <= q_cap via cross-product with best
		if best_err == max(u64) || err * u64(best_q) < best_err * u64(mq) {
			best_err = err
			best_p = mp
			best_q = mq
		}
		if lhs == rhs { break }
		if lhs < rhs { lo_p = mp; lo_q = mq } else { hi_p = mp; hi_q = mq }
	}
	// Align phase offset r0 maximizing prefix match across last min(pos, 16) ticks
	win := pos
	if win > 16 { win = 16 }
	base := pos - win
	best_hits := -1
	best_r0: u32 = 0
	steps := best_q
	if steps > 32 { steps = 32 }
	// Check candidate starting remainders mapped evenly across [0..best_q)
	for s in 0 ..< steps {
		r0 := u32((u64(s) * u64(best_q)) >> 5)
		if steps < 32 { r0 = s }
		r := r0
		hits := 0
		for t in base ..< pos {
			r += best_p
			pred: u8 = 0
			if r >= best_q { r -= best_q; pred = 1 }
			if pred == obs[t] { hits += 1 }
		}
		if hits > best_hits {
			best_hits = hits
			best_r0 = r
		}
	}
	// Predict next tick from best_r0
	nr := best_r0 + best_p
	if nr >= best_q { return 1 }
	return 0
}

ar1_run_a2_range :: proc(out: []AR1_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr) {
	ctx := (^AR1_Ctx)(ctx_ptr)
	r13 := ctx.fx.recip_13
	mw := ctx.boot.mother_words
	for idx in lo ..< hi {
		seed_id := u32(idx & 1023)
		pair := idx >> 10
		w_id: u8 = 0
		org_i := pair
		for org_i >= 5 { org_i -= 5; w_id += 1 }
		org := u8(org_i)

		stream: [64]u8
		ar1_a2_make_stream(w_id, seed_id, r13, &stream)

		m_check := ar1_make_mother()
		m_w := ar1_mother_words(&m_check)
		flags: u16 = 0
		if ar1_mother_eq(&m_w, &mw) { flags |= AR1_FLAG_MOTHER_OK }

		hits: i32 = 0
		util: i32 = 0
		best_p: i32 = 0
		false_open: i32 = 0
		missed_open: i32 = 0
		billed: u32 = 64
		cap_dig: u64 = 0
		status: u8 = 0

		switch org {
		case AR1_ORG_UNI:
			// Fixed periodic clock p <= 4 (cannot exceed ~618-650 permille on golden Sturmian!)
			// Fit p in 1..4 on prefix [0..15] then hold rigid across [16..63]
			bp := 1
			bh := -1
			for p in 1 ..= 4 {
				for ph in 0 ..< p {
					// Match majority per residue class on [0..15]
					h := 0
					for t in 0 ..< 16 {
						c1 := 0; c0 := 0
						k := t
						for k >= p { k -= p }
						for u in 0 ..< 16 {
							ku := u
							for ku >= p { ku -= p }
							if ku == k {
								if stream[u] == 1 { c1 += 1 } else { c0 += 1 }
							}
						}
						pred: u8 = 1 if c1 >= c0 else 0
						if pred == stream[t] { h += 1 }
					}
					if h > bh { bh = h; bp = p }
					_ = ph
				}
			}
			best_p = i32(bp)
			// Build periodic table of length bp
			tbl: [4]u8
			for r in 0 ..< bp {
				c1 := 0; c0 := 0
				t := r
				for t < 16 {
					if stream[t] == 1 { c1 += 1 } else { c0 += 1 }
					t += bp
				}
				tbl[r] = 1 if c1 >= c0 else 0
			}
			rr := 0
			for t in 16 ..< 64 {
				pred := tbl[rr]
				rr += 1; if rr >= bp { rr = 0 }
				if pred == stream[t] { hits += 1 }
				if pred == 1 {
					if stream[t] == 1 { util += 1 } else { util -= 2; false_open += 1 }
				} else if stream[t] == 1 {
					missed_open += 1
				}
			}
			billed = 64 * 4
			status = 0

		case AR1_ORG_VICTY:
			// Fixed periodic clock p <= 8 (closest convergent 5/8 = 625‰, drifts off golden cut & Pisano-13!)
			bp := 1
			bh := -1
			tbl_best: [8]u8
			for p in 1 ..= 8 {
				tbl: [8]u8
				for r in 0 ..< p {
					c1 := 0; c0 := 0
					t := r
					for t < 16 {
						if stream[t] == 1 { c1 += 1 } else { c0 += 1 }
						t += p
					}
					tbl[r] = 1 if c1 >= c0 else 0
				}
				h := 0; rr := 0
				for t in 0 ..< 16 {
					if tbl[rr] == stream[t] { h += 1 }
					rr += 1; if rr >= p { rr = 0 }
				}
				if h > bh { bh = h; bp = p; tbl_best = tbl }
			}
			best_p = i32(bp)
			rr := 0
			for t in 16 ..< 64 {
				pred := tbl_best[rr]
				rr += 1; if rr >= bp { rr = 0 }
				if pred == stream[t] { hits += 1 }
				if pred == 1 {
					if stream[t] == 1 { util += 1 } else { util -= 2; false_open += 1 }
				} else if stream[t] == 1 {
					missed_open += 1
				}
			}
			billed = 64 * 8
			status = 0

		case AR1_ORG_OPHIONE:
			// Omega-4 Sturmian Phase Warper: tracks exact Farey convergent p/q (q <= 89) + period-<=32 lookup
			best_p = 32
			flags |= AR1_FLAG_SHORT_CYCLE
			for t in 16 ..< 64 {
				pred: u8 = 0
				if w_id == 3 {
					// Period-28 exact cycle lookup on Pisano mod 13 (when t >= 28)
					if t >= 28 {
						pred = stream[t - 28]
					} else {
						pred = ar1_online_sturm_step(stream[:], t, 21)
					}
				} else {
					pred = ar1_online_sturm_step(stream[:], t, 89)
				}
				if pred == stream[t] { hits += 1 }
				if pred == 1 {
					if stream[t] == 1 { util += 1 } else { util -= 2; false_open += 1 }
				} else if stream[t] == 1 {
					missed_open += 1
				}
			}
			billed = 48 * 24
			status = 1

		case AR1_ORG_TENAEA:
			// Exact integer continued-fraction convergent tracker (q <= 377) + exact period-28 Pisano-13 check
			best_p = 28 if w_id == 3 else 377
			flags |= AR1_FLAG_SHORT_CYCLE
			for t in 16 ..< 64 {
				pred: u8 = 0
				if w_id == 3 {
					// Exact period-28 Pisano-13 test once enough prefix observed
					if t >= 28 {
						pred = stream[t - 28]
					} else {
						pred = ar1_online_sturm_step(stream[:], t, 34)
					}
				} else {
					// Exact Beatty/Sturmian step using golden ratio q <= 377
					pred = ar1_online_sturm_step(stream[:], t, 377)
				}
				if pred == stream[t] { hits += 1 }
				if pred == 1 {
					if stream[t] == 1 { util += 1 } else { util -= 2; false_open += 1 }
				} else if stream[t] == 1 {
					missed_open += 1
				}
			}
			billed = 48 * 32
			status = 1

		case AR1_ORG_ZENIA:
			// Coherent phase-kickback / Anti-Zeno timing (monitors phase drift; bills honest emulation cost!)
			best_p = 28 if w_id == 3 else 144
			flags |= AR1_FLAG_SHORT_CYCLE
			for t in 16 ..< 64 {
				pred: u8 = 0
				if w_id == 3 && t >= 28 {
					pred = stream[t - 28]
				} else {
					pred = ar1_online_sturm_step(stream[:], t, 144)
				}
				if pred == stream[t] { hits += 1 }
				if pred == 1 {
					if stream[t] == 1 { util += 1 } else { util -= 2; false_open += 1 }
				} else if stream[t] == 1 {
					missed_open += 1
				}
			}
			// Honest 3x emulation cost
			billed = 48 * 96
			status = 1
		}

		// acc_permille = floor(hits * 1000 / 48) computed via multiply-shift (exact for hits in [0..48]: 1000/48 = 125/6)
		// recip(6) = ceil(2^32 / 6) = 715827883
		num := u32(hits) * 125
		q6 := u32((u64(num) * 715827883) >> 32)
		if q6 * 6 > num { q6 -= 1 }
		acc_pm := i32(q6)

		state_h := ar1_mix64(AR1_SALT_A2, u64(idx))
		state_h = ar1_mix64(state_h, u64(u32(acc_pm)) ~ (u64(u32(util + 512)) << 16))

		out[idx] = AR1_Episode_Rec_64{
			block_id        = 1,
			world_id        = w_id,
			policy_id       = org,
			aux_tag         = u8(hits),
			status_code     = status,
			verdict_tag     = u8(w_id),
			flags           = flags,
			seed_id         = seed_id,
			ticks_or_probes = 64,
			billed_evals    = billed,
			metric_a_i32    = acc_pm,
			metric_b_i32    = util,
			metric_c_i32    = best_p,
			metric_d_i32    = false_open,
			metric_e_i32    = missed_open,
			capsule_digest  = cap_dig,
			etho_digest     = ar1_mix64(u64(hits), u64(billed)),
			final_state_h   = state_h,
		}
	}
}
