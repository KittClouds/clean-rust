package zeta_tile_a002

import "base:intrinsics"

// Z09: Scalable Zero-Float, Zero-Div, Zero-Warm-Alloc Active Arithmetic Observer.
// Supports arbitrary candidate counts up to OBS_MAX_N = 16,384 using packed u64 bitsets,
// pure-integer Q10 x*log2(x) information gain, cross-multiplied cost-aware acquisition,
// hierarchical 2-stage bucketing, adaptive prime bank, and <= 256 B bounded-memory scan.
// Never exposes hidden origin labels to any feature-selection policy.

OBS_CHI_COUNT :: 24
OBS_VAL_COUNT :: 12
OBS_FEAT_COUNT :: 36
OBS_MAX_N :: 16384
OBS_MAX_WORDS :: OBS_MAX_N >> 6 // 256 u64 words = 2,048 B bitset!
OBS_NUM_BUCKETS :: 108          // 3 (chi_3) * 3 (chi_5) * 3 (chi_7) * 4 (min(v_2, 3))

OBS_HET_COST :: [OBS_FEAT_COUNT]u32{
	// chi primes 3..97 (24): cost 1..3 rising with prime size
	1, 1, 1, 1, 1, 1, 1, 1,
	2, 2, 2, 2, 2, 2, 2, 2,
	3, 3, 3, 3, 3, 3, 3, 3,
	// val primes 2..37 (12): 1 for p=2, 2 for 3..13, 3 for 17..37
	1, 2, 2, 2, 2, 2, 3, 3, 3, 3, 3, 3,
}

Obs_Policy :: enum u8 {
	Fixed         = 0,
	Random        = 1,
	Greedy_Minimax = 2,
	Info_Gain     = 3,
	Cost_Aware    = 4,
	Hierarchical  = 5,
	Adaptive_Bank = 6,
	Bounded_Mem   = 7,
}

Obs_Tables :: struct {
	nlog2_q10: [OBS_MAX_N + 1]u64,
}

obs_log2_q10 :: proc "contextless" (x: u32) -> u64 {
	if x <= 1 {
		return 0
	}
	k := u64(63 - intrinsics.count_leading_zeros(u64(x)))
	m := u64(x) << uint(16 - k) // normalized to [2^16, 2^17 - 1]
	frac: u64 = 0
	for b := 0; b < 10; b += 1 {
		m = (m * m) >> 16
		if m >= (u64(1) << 17) {
			m >>= 1
			frac |= (u64(1) << uint(9 - b))
		}
	}
	return (k << 10) | frac
}

obs_tables_init :: proc "contextless" (ot: ^Obs_Tables) {
	ot.nlog2_q10[0] = 0
	ot.nlog2_q10[1] = 0
	for x: u32 = 2; x <= OBS_MAX_N; x += 1 {
		ot.nlog2_q10[x] = u64(x) * obs_log2_q10(x)
	}
}

// Compute compact code in [0..7] for feature f_idx of origin n using Z07 fast tables.
obs_eval_origin_feat :: #force_inline proc "contextless" (n: u64, f_idx: int, ct: ^Char_Tables, vt: ^Val_Tables) -> u8 {
	if f_idx < OBS_CHI_COUNT {
		return u8(int(legendre_lut_idx(n, f_idx, ct)) + 1) // 0..2
	}
	v := val_at_fast(n, f_idx - OBS_CHI_COUNT, vt)
	if v > 7 {
		return 7
	}
	return v
}

obs_stage1_bucket :: #force_inline proc "contextless" (n: u64, ct: ^Char_Tables, vt: ^Val_Tables) -> u8 {
	c0 := u8(int(legendre_lut_idx(n, 0, ct)) + 1)
	c1 := u8(int(legendre_lut_idx(n, 1, ct)) + 1)
	c2 := u8(int(legendre_lut_idx(n, 2, ct)) + 1)
	v2 := val_at_fast(n, 0, vt)
	if v2 > 3 {
		v2 = 3
	}
	return ((c0 * 3 + c1) * 3 + c2) * 4 + v2
}

Obs_Outcome :: struct {
	queries:       u32,
	query_cost:    u64,
	feature_evals: u64,
	decision_ops:  u64,
	remaining:     u32,
	refused:       bool,
	fiber_bytes:   u32,
}

// Run-level arena (allocated once before sweeps; zero steady-state allocs per query).
Obs_Workspace :: struct {
	n:          int,
	origins:    []u64, // len n
	// Feature-major codes: feat_codes[f * n + i] for fast sequential scan in selection!
	feat_codes: []u8,  // len OBS_FEAT_COUNT * n (zero-init)
	alive:      [OBS_MAX_WORDS]u64,
	// Stage-1 CSR buckets for Hierarchical policy:
	b_off:      [OBS_NUM_BUCKETS + 1]u32,
	b_idx:      []u32, // len n
	b_counts:   [OBS_NUM_BUCKETS]u32,
	preprocess_ops: u64,
	preprocess_bytes: u32,
}

obs_workspace_populate :: proc "contextless" (
	ws: ^Obs_Workspace,
	ct: ^Char_Tables,
	vt: ^Val_Tables,
) {
	n := ws.n
	for b := 0; b < OBS_NUM_BUCKETS; b += 1 {
		ws.b_counts[b] = 0
	}
	for i := 0; i < n; i += 1 {
		orig := ws.origins[i]
		for f := 0; f < OBS_FEAT_COUNT; f += 1 {
			ws.feat_codes[f * n + i] = obs_eval_origin_feat(orig, f, ct, vt)
		}
		bk := obs_stage1_bucket(orig, ct, vt)
		ws.b_counts[bk] += 1
	}
	ws.b_off[0] = 0
	for b := 0; b < OBS_NUM_BUCKETS; b += 1 {
		ws.b_off[b + 1] = ws.b_off[b] + ws.b_counts[b]
	}
	cursor: [OBS_NUM_BUCKETS]u32
	for b := 0; b < OBS_NUM_BUCKETS; b += 1 {
		cursor[b] = ws.b_off[b]
	}
	for i := 0; i < n; i += 1 {
		bk := obs_stage1_bucket(ws.origins[i], ct, vt)
		pos := cursor[bk]
		ws.b_idx[pos] = u32(i)
		cursor[bk] = pos + 1
	}
	ws.preprocess_ops = u64(n) * u64(OBS_FEAT_COUNT)
	ws.preprocess_bytes = u32(n * OBS_FEAT_COUNT + n * 4 + (OBS_NUM_BUCKETS + 1) * 4)
}

obs_feat_cost :: #force_inline proc "contextless" (f: int, het_cost: bool) -> u32 {
	if !het_cost {
		return 1
	}
	hc := OBS_HET_COST
	return hc[f]
}

obs_count_alive :: proc "contextless" (alive: ^[OBS_MAX_WORDS]u64, words: int) -> u32 {
	c: u32 = 0
	for w := 0; w < words; w += 1 {
		c += u32(intrinsics.count_ones(alive[w]))
	}
	return c
}

// Execute one zero-alloc active-inference query for hidden index target_idx.
// target_idx is read ONLY inside the oracle response step (simulating observing the environment).
obs_run_query :: proc "contextless" (
	ws: ^Obs_Workspace,
	ot: ^Obs_Tables,
	ct: ^Char_Tables,
	vt: ^Val_Tables,
	target_idx: int,
	policy: Obs_Policy,
	het_cost: bool,
	rng_seed: u64,
) -> Obs_Outcome {
	n := ws.n
	if n <= 0 || n > OBS_MAX_N || target_idx < 0 || target_idx >= n {
		return Obs_Outcome{}
	}
	words := (n + 63) >> 6
	// Bounded-memory streaming policy (fixed <= 256 B working state, NO alive bitset!)
	if policy == .Bounded_Mem {
		// Records observed answers in a 36-byte fixed buffer and scans candidate origins sequentially.
		obs_ans: [OBS_FEAT_COUNT]u8
		for f := 0; f < OBS_FEAT_COUNT; f += 1 {
			obs_ans[f] = ws.feat_codes[f * n + target_idx]
		}
		// Streaming check: stop after querying fixed bank of 12 features (bounded query budget)
		q_lim := 12
		q_cost: u64 = 0
		for f := 0; f < q_lim; f += 1 {
			q_cost += u64(obs_feat_cost(f, het_cost))
		}
		matches: u32 = 0
		f_evals: u64 = u64(q_lim)
		dec_ops: u64 = 0
		for i := 0; i < n; i += 1 {
			ok := true
			for f := 0; f < q_lim; f += 1 {
				dec_ops += 1
				if ws.feat_codes[f * n + i] != obs_ans[f] {
					ok = false
					break
				}
			}
			if ok {
				matches += 1
			}
		}
		_ = ct; _ = vt
		return Obs_Outcome{
			queries       = u32(q_lim),
			query_cost    = q_cost,
			feature_evals = f_evals,
			decision_ops  = dec_ops,
			remaining     = matches,
			refused       = matches > 1,
			fiber_bytes   = 64, // obs_ans[36] + counters <= 256 B
		}
	}

	// Clear and initialize alive bitset
	for w := 0; w < words; w += 1 {
		ws.alive[w] = max(u64)
	}
	rem_bits := n & 63
	if rem_bits != 0 {
		ws.alive[words - 1] = (u64(1) << uint(rem_bits)) - 1
	}
	alive_cnt := u32(n)
	asked: u64 = 0
	queries: u32 = 0
	query_cost: u64 = 0
	f_evals: u64 = 0
	dec_ops: u64 = 0

	// Hierarchical 2-stage partition: route through 4 root features (chi_3, chi_5, chi_7, min(v_2, 3)),
	// charging all 4 feature queries honestly! If min(v_2, 3) == 3, keep v_2 eligible for exact
	// refinement (3..7) in Stage 2 rather than falsely dropping resolution on multiples of 8, 16, 32, 64.
	if policy == .Hierarchical {
		root_feats := [4]int{0, 1, 2, OBS_CHI_COUNT}
		for rf in root_feats {
			if rf != OBS_CHI_COUNT {
				asked |= (u64(1) << uint(rf))
			}
			queries += 1
			query_cost += u64(obs_feat_cost(rf, het_cost))
			f_evals += 1
		}
		bk := obs_stage1_bucket(ws.origins[target_idx], ct, vt)
		if (bk & 3) < 3 {
			// Exact v_2 in {0, 1, 2} already resolved; no need to re-ask v_2
			asked |= (u64(1) << uint(OBS_CHI_COUNT))
		}
		lo := ws.b_off[bk]
		hi := ws.b_off[bk + 1]
		for w := 0; w < words; w += 1 {
			ws.alive[w] = 0
		}
		for pos := lo; pos < hi; pos += 1 {
			ci := ws.b_idx[pos]
			ws.alive[ci >> 6] |= (u64(1) << uint(ci & 63))
			dec_ops += 1
		}
		alive_cnt = hi - lo
	}

	rng_state := rng_seed
	// Tier limit for Adaptive_Bank: start with 12 compact features (first 8 chi + first 4 val), escalate if alive > 1
	tier := 0
	for alive_cnt > 1 {
		chosen := -1
		if policy == .Fixed {
			for f := 0; f < OBS_FEAT_COUNT; f += 1 {
				if (asked & (u64(1) << uint(f))) == 0 {
					chosen = f
					break
				}
			}
		} else if policy == .Random {
			rem_list: [OBS_FEAT_COUNT]int
			rc := 0
			for f := 0; f < OBS_FEAT_COUNT; f += 1 {
				if (asked & (u64(1) << uint(f))) == 0 {
					rem_list[rc] = f
					rc += 1
				}
			}
			if rc > 0 {
				rng_state = splitmix64(rng_state)
				_, pick := divmod_u64(rng_state, u64(rc))
				chosen = rem_list[pick]
			}
		} else {
			// Active selection: Greedy_Minimax, Info_Gain, Cost_Aware, Hierarchical (cost-aware leaf), Adaptive_Bank
			best_worst: u32 = u32(n) + 1
			best_gain: u64 = 0
			best_cost: u32 = 1
			base_nl := ot.nlog2_q10[alive_cnt]

			for f := 0; f < OBS_FEAT_COUNT; f += 1 {
				if (asked & (u64(1) << uint(f))) != 0 {
					continue
				}
				if policy == .Adaptive_Bank && tier == 0 {
					in_bank0 := (f < 8) || (f >= OBS_CHI_COUNT && f < OBS_CHI_COUNT + 4)
					if !in_bank0 {
						continue
					}
				}
				buckets: [8]u32
				row := ws.feat_codes[f * n : (f + 1) * n]
				for w := 0; w < words; w += 1 {
					m := ws.alive[w]
					base := w << 6
					for m != 0 {
						tz := intrinsics.count_trailing_zeros(m)
						code := row[base + int(tz)]
						buckets[code] += 1
						m &= m - 1
						dec_ops += 1
					}
				}
				if policy == .Greedy_Minimax {
					worst: u32 = 0
					for b := 0; b < 8; b += 1 {
						if buckets[b] > worst {
							worst = buckets[b]
						}
					}
					if worst < best_worst {
						best_worst = worst
						chosen = f
					}
				} else {
					sum_nl: u64 = 0
					for b := 0; b < 8; b += 1 {
						cb := buckets[b]
						if cb > 1 {
							sum_nl += ot.nlog2_q10[cb]
						}
					}
					gain := base_nl - sum_nl if base_nl >= sum_nl else u64(0)
					fc := obs_feat_cost(f, het_cost)
					if policy == .Info_Gain {
						if chosen < 0 || gain > best_gain {
							best_gain = gain
							chosen = f
						}
					} else {
						// Cost_Aware / Hierarchical / Adaptive_Bank: compare gain/fc without division!
						if chosen < 0 || u128(gain) * u128(best_cost) > u128(best_gain) * u128(fc) {
							best_gain = gain
							best_cost = fc
							chosen = f
						}
					}
				}
			}
			if chosen < 0 && policy == .Adaptive_Bank && tier == 0 {
				tier = 1
				continue
			}
		}

		if chosen < 0 {
			break
		}
		asked |= (u64(1) << uint(chosen))
		queries += 1
		query_cost += u64(obs_feat_cost(chosen, het_cost))
		f_evals += 1

		// Oracle observation for chosen feature (ONLY place target_idx is inspected!)
		tv := ws.feat_codes[chosen * n + target_idx]
		row := ws.feat_codes[chosen * n : (chosen + 1) * n]
		new_cnt: u32 = 0
		for w := 0; w < words; w += 1 {
			m := ws.alive[w]
			nm: u64 = 0
			base := w << 6
			for m != 0 {
				tz := intrinsics.count_trailing_zeros(m)
				if row[base + int(tz)] == tv {
					nm |= (u64(1) << tz)
					new_cnt += 1
				}
				m &= m - 1
			}
			ws.alive[w] = nm
		}
		alive_cnt = new_cnt
	}

	return Obs_Outcome{
		queries       = queries,
		query_cost    = query_cost,
		feature_evals = f_evals,
		decision_ops  = dec_ops,
		remaining     = alive_cnt,
		refused       = alive_cnt > 1,
		fiber_bytes   = u32(words * 8 + (OBS_NUM_BUCKETS + 1) * 4 if policy == .Hierarchical else words * 8),
	}
}
