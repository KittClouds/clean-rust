package aether_mnemosyne

// ============================================================================
// AM-G1 · Σ0 (Packed KV POPCNT) vs Σ1 (Hebbian) vs Σ1+ (1-Step Integer Delta
// FOEM Q4) vs Σ2 (Factorized SWAR/POPCNT, 512 B payload).
// Pure integer arithmetic, zero heap allocations.
// ============================================================================

AM_Cap_Row :: struct {
	n_items:      int,
	s0_hits:      u32,
	s1_heb_hits:  u32,
	s1p_del_hits: u32,
	s2_fac_hits:  u32,
	total_bits:   u32,
}

AM_FOEM_Result :: struct {
	rows:               [5]AM_Cap_Row,
	overwrite_heb_hits: u32,
	overwrite_del_hits: u32,
	overwrite_total:    u32,
	max_abs_mdel:       i64,
	overflow_detected:  bool,
}

am_mdel_mul_vec :: proc "contextless" (m: ^[AM_D][AM_D]i16, k: u64, out: ^[AM_D]i64) {
	for r in 0 ..< AM_D {
		acc: i64 = 0
		row := m[r]
		for c in 0 ..< AM_D {
			kv: i64 = 1 if ((k >> uint(c)) & 1) != 0 else -1
			acc += i64(row[c]) * kv
		}
		out[r] = acc
	}
}

am_mdel_write_q4 :: proc "contextless" (m: ^[AM_D][AM_D]i16, k, v: u64) -> (max_abs: i64, overflowed: bool) {
	rec: [AM_D]i64
	am_mdel_mul_vec(m, k, &rec)
	for r in 0 ..< AM_D {
		vi: i64 = 1 if ((v >> uint(r)) & 1) != 0 else -1
		// Arithmetic right shift by log2(64) = 6 (matches Python (M @ k) >> 6 exactly!)
		rec_q4 := rec[r] >> AM_LOG2_D
		err := (vi << AM_Q4_SHIFT) - rec_q4
		for c in 0 ..< AM_D {
			kc: i64 = 1 if ((k >> uint(c)) & 1) != 0 else -1
			nv := i64(m[r][c]) + err * kc
			av := -nv if nv < 0 else nv
			if av > max_abs { max_abs = av }
			if av > 32767 {
				overflowed = true
				nv = 32767 if nv > 0 else -32767
			}
			m[r][c] = i16(nv)
		}
	}
	return max_abs, overflowed
}

am_mheb_write :: proc "contextless" (m: ^[AM_D][AM_D]i16, k, v: u64) {
	for r in 0 ..< AM_D {
		vi: i16 = 1 if ((v >> uint(r)) & 1) != 0 else -1
		for c in 0 ..< AM_D {
			kc: i16 = 1 if ((k >> uint(c)) & 1) != 0 else -1
			m[r][c] += vi * kc
		}
	}
}

am_run_foem_bench :: proc "contextless" (core: ^Aether_Core) -> (res: AM_FOEM_Result) {
	NS := [5]int{8, 16, 24, 32, 48}
	SEEDS :: 16
	for ni in 0 ..< 5 {
		N := NS[ni]
		row := &res.rows[ni]
		row.n_items = N
		row.total_bits = u32(SEEDS * N * AM_D)
		for seed in 0 ..< SEEDS {
			rng := am_rng_seed(u64(1000 + 100 * N + seed))
			ks: [48]u64
			vs: [48]u64
			for i in 0 ..< N {
				ks[i] = am_rng_u64(&rng)
				vs[i] = am_rng_u64(&rng)
			}
			core.m_heb = {}
			core.m_del = {}
			for i in 0 ..< N {
				am_mheb_write(&core.m_heb, ks[i], vs[i])
				mx, ov := am_mdel_write_q4(&core.m_del, ks[i], vs[i])
				if mx > res.max_abs_mdel { res.max_abs_mdel = mx }
				if ov { res.overflow_detected = true }
			}
			// Σ0 & Σ2 factorized bank capped at R=32 (LRU keeps last 32 pairs -> 512 B payload!)
			start := N - AM_MAX_FACTOR if N > AM_MAX_FACTOR else 0
			fcnt := N - start
			for i in 0 ..< fcnt {
				core.factors[i] = FOEM_Factor_32{
					key_bits = ks[start + i],
					val_bits = vs[start + i],
					coeff_q4 = 16,
					op_kind  = 0,
				}
			}
			raw_h: [AM_D]i64
			raw_d: [AM_D]i64
			raw_f: [AM_D]i64
			for i in 0 ..< N {
				q := ks[i]
				// Σ0 nearest Hamming neighbor via POPCNT
				best_j := 0
				best_dot := i64(-999)
				raw_f = {}
				for j in 0 ..< fcnt {
					dt := am_bipolar_dot64(core.factors[j].key_bits, q)
					if dt > best_dot {
						best_dot = dt
						best_j = j
					}
					vb := core.factors[j].val_bits
					for r in 0 ..< AM_D {
						raw_f[r] += dt if ((vb >> uint(r)) & 1) != 0 else -dt
					}
				}
				row.s0_hits += u32(am_agree_bits(core.factors[best_j].val_bits, vs[i]))
				row.s2_fac_hits += u32(am_agree_bits(am_pack64_from_i64(&raw_f), vs[i]))

				am_mdel_mul_vec(&core.m_heb, q, &raw_h)
				row.s1_heb_hits += u32(am_agree_bits(am_pack64_from_i64(&raw_h), vs[i]))

				am_mdel_mul_vec(&core.m_del, q, &raw_d)
				row.s1p_del_hits += u32(am_agree_bits(am_pack64_from_i64(&raw_d), vs[i]))
			}
		}
	}

	// 1B. Contradictory Overwrite (write 24 pairs, overwrite first 8 with ~v!)
	res.overwrite_total = u32(SEEDS * 8 * AM_D)
	for seed in 0 ..< SEEDS {
		rng := am_rng_seed(u64(5000 + seed))
		ks: [24]u64
		vs: [24]u64
		core.m_heb = {}
		core.m_del = {}
		for i in 0 ..< 24 {
			ks[i] = am_rng_u64(&rng)
			vs[i] = am_rng_u64(&rng)
			am_mheb_write(&core.m_heb, ks[i], vs[i])
			mx, ov := am_mdel_write_q4(&core.m_del, ks[i], vs[i])
			if mx > res.max_abs_mdel { res.max_abs_mdel = mx }
			if ov { res.overflow_detected = true }
		}
		for i in 0 ..< 8 {
			inv_v := ~vs[i]
			am_mheb_write(&core.m_heb, ks[i], inv_v)
			mx, ov := am_mdel_write_q4(&core.m_del, ks[i], inv_v)
			if mx > res.max_abs_mdel { res.max_abs_mdel = mx }
			if ov { res.overflow_detected = true }
		}
		raw_h: [AM_D]i64
		raw_d: [AM_D]i64
		for i in 0 ..< 8 {
			inv_v := ~vs[i]
			am_mdel_mul_vec(&core.m_heb, ks[i], &raw_h)
			res.overwrite_heb_hits += u32(am_agree_bits(am_pack64_from_i64(&raw_h), inv_v))
			am_mdel_mul_vec(&core.m_del, ks[i], &raw_d)
			res.overwrite_del_hits += u32(am_agree_bits(am_pack64_from_i64(&raw_d), inv_v))
		}
	}
	return res
}
