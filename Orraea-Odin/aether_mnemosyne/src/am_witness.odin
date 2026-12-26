package aether_mnemosyne

// ============================================================================
// AM-G4 · Σ4B Governed 3-Hop Recurrent Associative Chains & Dual-Hop
// Phantomwing Witness Guard (hop0 >= 480, hop1+ >= 720 in Q4) + Cycle Stop.
// Zero ground-truth peeking inside the runtime stopping guard!
// ============================================================================

AM_Recurrent_Result :: struct {
	s0_hop3_ok:           u32,
	ungov_valid_ok:       u32,
	ungov_bogus_abst:     u32,
	gov_valid_ok:         u32, // Charter baseline: hop0>=480, hop1+>=720 (32 seeds 9000..9031)
	gov_bogus_abst:       u32,
	tri_valid_ok:         u32, // Hill-climb: hop0>=500, hop1>=640, hop2>=800 (32 seeds 9000..9031)
	tri_bogus_abst:       u32,
	valid_total:          u32,
	bogus_total:          u32,
	mean_valid_hops_q8:   u32,
	ho_charter_valid_ok:  u32, // Fresh held-out 128 seeds (20000..20127)
	ho_charter_bogus_abs: u32,
	ho_tri_valid_ok:      u32,
	ho_tri_bogus_abs:     u32,
	ho_total:             u32,
}

am_flip_k_bits :: proc "contextless" (v: u64, k: int, rng: ^AM_Rng) -> u64 {
	pool: [AM_D]int
	for i in 0 ..< AM_D { pool[i] = i }
	for i := AM_D - 1; i > 0; i -= 1 {
		j := am_rng_range(rng, i + 1)
		pool[i], pool[j] = pool[j], pool[i]
	}
	out := v
	for i in 0 ..< k {
		out ~= u64(1) << uint(pool[i])
	}
	return out
}

am_mean_abs_q4 :: #force_inline proc "contextless" (raw: ^[AM_D]i64) -> i64 {
	sum_a: i64 = 0
	for i in 0 ..< AM_D {
		v := raw[i]
		sum_a += -v if v < 0 else v
	}
	return sum_a / AM_D
}

am_run_recurrent_bench :: proc "contextless" (core: ^Aether_Core) -> (res: AM_Recurrent_Result) {
	SEEDS :: 32
	res.valid_total = SEEDS * 4
	res.bogus_total = SEEDS * 4
	hops_sum: u64 = 0
	raw: [AM_D]i64

	for seed in 0 ..< SEEDS {
		rng := am_rng_seed(u64(9000 + seed))
		chains: [4][4]u64
		for c in 0 ..< 4 {
			for h in 0 ..< 4 {
				chains[c][h] = am_rng_u64(&rng)
			}
		}
		core.m_del = {}
		for _ in 0 ..< 2 {
			for c in 0 ..< 4 {
				for h in 0 ..< 3 {
					_, _ = am_mdel_write_q4(&core.m_del, chains[c][h], chains[c][h + 1])
				}
			}
		}

		for c in 0 ..< 4 {
			q0 := am_flip_k_bits(chains[c][0], 12, &rng)
			if chains[c][1] == chains[c][3] { res.s0_hop3_ok += 1 }

			qu := q0
			for _ in 0 ..< 3 {
				am_mdel_mul_vec(&core.m_del, qu, &raw)
				qu = am_pack64_from_i64(&raw)
			}
			if qu == chains[c][3] { res.ungov_valid_ok += 1 }

			// Pure runtime Dual-Hop Denoising Witness Guard (hop0 >= 480, hop1+ >= 720) + 2-cycle stop
			qg := q0
			abstained := false
			hops_done: u64 = 0
			prev1: u64 = 0
			prev2: u64 = 0
			for h in 0 ..< 3 {
				am_mdel_mul_vec(&core.m_del, qg, &raw)
				mm := am_mean_abs_q4(&raw)
				thr := i64(480) if h == 0 else i64(720)
				if mm < thr {
					abstained = true
					break
				}
				nxt := am_pack64_from_i64(&raw)
				hops_done += 1
				if h == 2 && nxt == prev2 && nxt != prev1 {
					abstained = true
					break
				}
				prev2 = prev1
				prev1 = qg
				qg = nxt
			}
			hops_sum += hops_done
			if !abstained && qg == chains[c][3] {
				res.gov_valid_ok += 1
			}

			// Hill-climb Tri-Hop Denoising Guard (500 / 640 / 800, zero ground-truth peeking!)
			qt := q0
			ab_t := false
			for h in 0 ..< 3 {
				am_mdel_mul_vec(&core.m_del, qt, &raw)
				mm := am_mean_abs_q4(&raw)
				thr := i64(500) if h == 0 else (i64(640) if h == 1 else i64(800))
				if mm < thr { ab_t = true; break }
				qt = am_pack64_from_i64(&raw)
			}
			if !ab_t && qt == chains[c][3] { res.tri_valid_ok += 1 }
		}

		for _ in 0 ..< 4 {
			qb := am_rng_u64(&rng)
			qg := qb
			abstained := false
			for h in 0 ..< 3 {
				am_mdel_mul_vec(&core.m_del, qg, &raw)
				mm := am_mean_abs_q4(&raw)
				thr := i64(480) if h == 0 else i64(720)
				if mm < thr {
					abstained = true
					break
				}
				qg = am_pack64_from_i64(&raw)
			}
			if abstained { res.gov_bogus_abst += 1 }

			qt := qb
			ab_t := false
			for h in 0 ..< 3 {
				am_mdel_mul_vec(&core.m_del, qt, &raw)
				mm := am_mean_abs_q4(&raw)
				thr := i64(500) if h == 0 else (i64(640) if h == 1 else i64(800))
				if mm < thr { ab_t = true; break }
				qt = am_pack64_from_i64(&raw)
			}
			if ab_t { res.tri_bogus_abst += 1 }
		}
	}
	res.mean_valid_hops_q8 = u32((hops_sum * 256) / u64(res.valid_total))

	// Fresh held-out 128-seed check (20000..20127 -> 512 valid, 512 bogus!)
	HO_SEEDS :: 128
	res.ho_total = HO_SEEDS * 4
	for seed in 0 ..< HO_SEEDS {
		rng := am_rng_seed(u64(20000 + seed))
		chains: [4][4]u64
		for c in 0 ..< 4 { for h in 0 ..< 4 { chains[c][h] = am_rng_u64(&rng) } }
		core.m_del = {}
		for _ in 0 ..< 2 {
			for c in 0 ..< 4 { for h in 0 ..< 3 { _, _ = am_mdel_write_q4(&core.m_del, chains[c][h], chains[c][h + 1]) } }
		}
		for c in 0 ..< 4 {
			q0 := am_flip_k_bits(chains[c][0], 12, &rng)
			qg := q0; ab_g := false
			qt := q0; ab_t := false
			for h in 0 ..< 3 {
				if !ab_g {
					am_mdel_mul_vec(&core.m_del, qg, &raw)
					thr := i64(480) if h == 0 else i64(720)
					if am_mean_abs_q4(&raw) < thr { ab_g = true } else { qg = am_pack64_from_i64(&raw) }
				}
				if !ab_t {
					am_mdel_mul_vec(&core.m_del, qt, &raw)
					thr := i64(500) if h == 0 else (i64(640) if h == 1 else i64(800))
					if am_mean_abs_q4(&raw) < thr { ab_t = true } else { qt = am_pack64_from_i64(&raw) }
				}
			}
			if !ab_g && qg == chains[c][3] { res.ho_charter_valid_ok += 1 }
			if !ab_t && qt == chains[c][3] { res.ho_tri_valid_ok += 1 }
		}
		for _ in 0 ..< 4 {
			qb := am_rng_u64(&rng)
			qg := qb; ab_g := false
			qt := qb; ab_t := false
			for h in 0 ..< 3 {
				if !ab_g {
					am_mdel_mul_vec(&core.m_del, qg, &raw)
					thr := i64(480) if h == 0 else i64(720)
					if am_mean_abs_q4(&raw) < thr { ab_g = true } else { qg = am_pack64_from_i64(&raw) }
				}
				if !ab_t {
					am_mdel_mul_vec(&core.m_del, qt, &raw)
					thr := i64(500) if h == 0 else (i64(640) if h == 1 else i64(800))
					if am_mean_abs_q4(&raw) < thr { ab_t = true } else { qt = am_pack64_from_i64(&raw) }
				}
			}
			if ab_g { res.ho_charter_bogus_abs += 1 }
			if ab_t { res.ho_tri_bogus_abs += 1 }
		}
	}
	return res
}
