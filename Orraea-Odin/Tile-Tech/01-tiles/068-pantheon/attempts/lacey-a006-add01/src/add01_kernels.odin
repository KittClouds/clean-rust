package lacey_a006_add01

// ============================================================================
// MORPHOSIS · ADDENDUM 01 · Additional Donor Arm Inheriting ZETA-a002
// Strictly preserves ZETA-a002's three independent kernel contracts:
//   1. zeta_arith_core (Char_Tables, Val_Tables, Char_FP_16, Val_Vec_32)
//   2. zeta_observer   (Obs_Tables, Obs_Workspace, hierarchical Stage-1 routing)
//   3. zeta_exterior   (wedge2_d4, bareiss_det_i128, novelty_gate_combined)
// Zero floats, zero do, ZERO-DIV `/` `%`, zero hidden regime labels!
// ============================================================================

import "base:intrinsics"
import z2 "../../zeta-a002/zeta_tile_a002/src"

// ── Priority 1: M02 EQUIVALENTIA Hierarchical Active Observation ──

Rx_Mode :: enum u8 {
	Flat_Hyp_Minimax    = 0,
	Flat_Rx_Minimax     = 1,
	Hier_Hyp_Minimax    = 2,
	Hier_Rx_Minimax     = 3,
	Hier_Cost_Rx        = 4,
	Bounded_Mem_Rx      = 5,
}

// Compute ground-truth safe reaction class for origin n (used ONLY in evaluator/oracle mapping;
// selector policies inspect ONLY feature buckets & distinct Rx counts over the alive fiber!).
// Variant A (hard=false): 6 classes over (chi_3, v_2, v_3, v_5).
// Variant B (hard=true):  8 classes mixing higher primes (chi_11, chi_13, v_2, v_3, v_7, v_11) so Stage-1 cannot trivially finish!
m02_rx_class_of :: proc "contextless" (n: u64, ct: ^z2.Char_Tables, vt: ^z2.Val_Tables, hard: bool) -> u8 {
	if !hard {
		c3 := z2.legendre_lut_idx(n, 0, ct)
		v2 := z2.val_at_fast(n, 0, vt)
		v3 := z2.val_at_fast(n, 1, vt)
		v5 := z2.val_at_fast(n, 2, vt)
		if v5 >= 1 {
			return 5 if c3 == 1 else 4
		}
		if v3 >= 1 { return 3 }
		if v2 >= 2 { return 2 }
		if v2 == 1 { return 1 }
		return 0
	}
	// Hard variant: depends on mid-bank features (chi_11=idx4, chi_13=idx5, v_7=idx3, v_11=idx4)
	// plus v_2>=2 parity — forces genuine multi-stage active narrowing!
	c11 := z2.legendre_lut_idx(n, 4, ct)
	c13 := z2.legendre_lut_idx(n, 5, ct)
	v7  := z2.val_at_fast(n, 3, vt)
	v11 := z2.val_at_fast(n, 4, vt)
	b0: u8 = 1 if c11 < 0 else 0
	b1: u8 = 1 if c13 < 0 else 0
	b2: u8 = 1 if (v7 >= 1 || v11 >= 1) else 0
	return (b2 << 2) | (b1 << 1) | b0 // 0..7
}

M02_Result :: struct {
	queries:       u32,
	query_cost:    u64,
	feature_evals: u64,
	dec_ops:       u64,
	residual_hyps: u32,
	residual_rxs:  u8,
	resolved_ok:   bool,
	refused:       bool,
	fiber_bytes:   u32,
}

m02_distinct_rx_mask :: #force_inline proc "contextless" (alive: ^[z2.OBS_MAX_WORDS]u64, words: int, rx_labels: []u8) -> (mask: u8, cnt: u8) {
	m: u8 = 0
	for w := 0; w < words; w += 1 {
		bits := alive[w]
		base := w << 6
		for bits != 0 {
			tz := intrinsics.count_trailing_zeros(bits)
			m |= (u8(1) << uint(rx_labels[base + int(tz)]))
			bits &= bits - 1
		}
	}
	return m, u8(intrinsics.count_ones(u32(m)))
}

m02_run_query :: proc "contextless" (
	ws: ^z2.Obs_Workspace,
	rx_labels: []u8,
	ct: ^z2.Char_Tables,
	vt: ^z2.Val_Tables,
	target_idx: int,
	mode: Rx_Mode,
	het_cost: bool,
) -> M02_Result {
	n := ws.n
	if n <= 0 || n > z2.OBS_MAX_N || target_idx < 0 || target_idx >= n {
		return M02_Result{}
	}
	words := (n + 63) >> 6

	if mode == .Bounded_Mem_Rx {
		obs_ans: [z2.OBS_FEAT_COUNT]u8
		q_lim := 8
		q_cost: u64 = 0
		for f := 0; f < q_lim; f += 1 {
			obs_ans[f] = ws.feat_codes[f * n + target_idx]
			q_cost += u64(z2.obs_feat_cost(f, het_cost))
		}
		rx_m: u8 = 0
		hyps: u32 = 0
		dops: u64 = 0
		for i := 0; i < n; i += 1 {
			ok := true
			for f := 0; f < q_lim; f += 1 {
				dops += 1
				if ws.feat_codes[f * n + i] != obs_ans[f] { ok = false; break }
			}
			if ok {
				hyps += 1
				rx_m |= (u8(1) << uint(rx_labels[i]))
			}
		}
		rc := u8(intrinsics.count_ones(u32(rx_m)))
		return M02_Result{
			queries = u32(q_lim), query_cost = q_cost, feature_evals = u64(q_lim),
			dec_ops = dops, residual_hyps = hyps, residual_rxs = rc,
			resolved_ok = (rc == 1), refused = (rc > 1), fiber_bytes = 64,
		}
	}

	// Init alive bitset
	for w := 0; w < words; w += 1 { ws.alive[w] = max(u64) }
	rem_bits := n & 63
	if rem_bits != 0 { ws.alive[words - 1] = (u64(1) << uint(rem_bits)) - 1 }
	alive_cnt := u32(n)
	asked: u64 = 0
	queries: u32 = 0
	q_cost: u64 = 0
	f_evals: u64 = 0
	dec_ops: u64 = 0

	use_hier := (mode == .Hier_Hyp_Minimax || mode == .Hier_Rx_Minimax || mode == .Hier_Cost_Rx)
	use_rx_stop := (mode == .Flat_Rx_Minimax || mode == .Hier_Rx_Minimax || mode == .Hier_Cost_Rx)

	if use_hier {
		root_feats := [4]int{0, 1, 2, z2.OBS_CHI_COUNT}
		for rf in root_feats {
			if rf != z2.OBS_CHI_COUNT { asked |= (u64(1) << uint(rf)) }
			queries += 1
			q_cost += u64(z2.obs_feat_cost(rf, het_cost))
			f_evals += 1
		}
		bk := z2.obs_stage1_bucket(ws.origins[target_idx], ct, vt)
		if (bk & 3) < 3 {
			asked |= (u64(1) << uint(z2.OBS_CHI_COUNT))
		}
		lo := ws.b_off[bk]; hi := ws.b_off[bk + 1]
		for w := 0; w < words; w += 1 { ws.alive[w] = 0 }
		for pos := lo; pos < hi; pos += 1 {
			ci := ws.b_idx[pos]
			ws.alive[ci >> 6] |= (u64(1) << uint(ci & 63))
			dec_ops += 1
		}
		alive_cnt = hi - lo
	}

	_, rx_cnt := m02_distinct_rx_mask(&ws.alive, words, rx_labels)
	for (use_rx_stop && rx_cnt > 1) || (!use_rx_stop && alive_cnt > 1) {
		best_f := -1
		best_worst: u32 = u32(n) + 1
		best_rx_worst: u32 = 16
		best_cost: u32 = 1

		for f := 0; f < z2.OBS_FEAT_COUNT; f += 1 {
			if (asked & (u64(1) << uint(f))) != 0 { continue }
			row := ws.feat_codes[f * n : (f + 1) * n]
			if !use_rx_stop {
				buckets: [8]u32
				for w := 0; w < words; w += 1 {
					m := ws.alive[w]; base := w << 6
					for m != 0 {
						tz := intrinsics.count_trailing_zeros(m)
						buckets[row[base + int(tz)]] += 1
						m &= m - 1
						dec_ops += 1
					}
				}
				worst: u32 = 0
				for b := 0; b < 8; b += 1 {
					if buckets[b] > worst { worst = buckets[b] }
				}
				if worst < best_worst { best_worst = worst; best_f = f }
			} else {
				// Reaction-class minimax (zero-div): minimize max distinct Rx_Class count inside any outcome bucket!
				b_rx_mask: [8]u8
				for w := 0; w < words; w += 1 {
					m := ws.alive[w]; base := w << 6
					for m != 0 {
						tz := intrinsics.count_trailing_zeros(m)
						idx := base + int(tz)
						b_rx_mask[row[idx]] |= (u8(1) << uint(rx_labels[idx]))
						m &= m - 1
						dec_ops += 1
					}
				}
				worst_rx: u32 = 0
				for b := 0; b < 8; b += 1 {
					rc := u32(intrinsics.count_ones(u32(b_rx_mask[b])))
					if rc > worst_rx { worst_rx = rc }
				}
				fc := z2.obs_feat_cost(f, het_cost)
				if mode == .Hier_Cost_Rx {
					// Zero-div cost-weighted minimax score: minimize worst_rx * fc (tie break lower fc, lower f)!
					// Specifically reward features that strictly shrink rx_cnt at lowest cost:
					if worst_rx < u32(rx_cnt) {
						score_new := u64(worst_rx) * u64(fc)
						score_best := u64(best_rx_worst) * u64(best_cost)
						if best_f < 0 || score_new < score_best || (score_new == score_best && fc < best_cost) {
							best_rx_worst = worst_rx; best_cost = fc; best_f = f
						}
					} else if best_f < 0 {
						best_rx_worst = worst_rx; best_cost = fc; best_f = f
					}
				} else {
					if worst_rx < best_rx_worst { best_rx_worst = worst_rx; best_f = f }
				}
			}
		}

		if best_f < 0 { break }
		asked |= (u64(1) << uint(best_f))
		queries += 1
		q_cost += u64(z2.obs_feat_cost(best_f, het_cost))
		f_evals += 1

		tv := ws.feat_codes[best_f * n + target_idx]
		row := ws.feat_codes[best_f * n : (best_f + 1) * n]
		new_cnt: u32 = 0
		for w := 0; w < words; w += 1 {
			m := ws.alive[w]; nm: u64 = 0; base := w << 6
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
		_, rx_cnt = m02_distinct_rx_mask(&ws.alive, words, rx_labels)
	}

	resolved := (rx_cnt == 1) if use_rx_stop else (alive_cnt == 1)
	refused := (rx_cnt > 1) if use_rx_stop else (alive_cnt > 1)
	fbytes := u32(words * 8 + (z2.OBS_NUM_BUCKETS + 1) * 4 if use_hier else words * 8)
	return M02_Result{
		queries = queries, query_cost = q_cost, feature_evals = f_evals,
		dec_ops = dec_ops, residual_hyps = alive_cnt, residual_rxs = rx_cnt,
		resolved_ok = resolved, refused = refused, fiber_bytes = fbytes,
	}
}

// ── Priorities 2, 3, 4: Zero-Float Z^4 Plasticity + Reliability-Conditioned Admission ──

Adm_Policy :: enum u8 {
	Utility_Only            = 0,
	Recurrence_Only         = 1,
	Util_Plus_Recur         = 2,
	Structural_Only         = 3,
	Combined_Fixed_R2       = 4,
	Reliability_Conditioned = 5, // Infers feedback reliability online! ZERO regime labels!
}

gcd_u64 :: proc "contextless" (a, b: u64) -> u64 {
	x := a; y := b
	for y != 0 {
		_, r := z2.divmod_u64(x, y)
		x = y; y = r
	}
	return x
}

canonical_z4 :: proc "contextless" (v: [4]i128) -> [4]i128 {
	g: u64 = 0
	for i := 0; i < 4; i += 1 {
		av := u64(z2.abs_i128(v[i]))
		g = gcd_u64(g, av)
	}
	out := v
	if g > 1 {
		gi := i128(g)
		for i := 0; i < 4; i += 1 {
			q, _, _ := z2.div_exact_i128(out[i], gi)
			out[i] = q
		}
	}
	for i := 0; i < 4; i += 1 {
		if out[i] != 0 {
			if out[i] < 0 {
				for j := 0; j < 4; j += 1 { out[j] = -out[j] }
			}
			break
		}
	}
	return out
}

z4_eq :: proc "contextless" (a, b: [4]i128) -> bool {
	return a[0] == b[0] && a[1] == b[1] && a[2] == b[2] && a[3] == b[3]
}

// Live ZETA-a002 exterior collinearity check (zero floats, zero div!).
z4_is_collinear :: proc "contextless" (u, v: [4]i128) -> bool {
	w, ok := z2.wedge2_d4(u, v)
	if !ok { return false }
	return z2.wedge2_max_abs(w) == 0
}

Plast_Slot :: struct {
	active:   bool,
	v:        [4]i128,
	hits:     i32,
	util:     i32,
	last_obs: bool,
	tag:      u8, // Evaluator-only tag (0=true_e, 1=nuis, 2=corrupt); NEVER read by policy!
}

Pend_Entry :: struct {
	active:   bool,
	key:      [4]i128,
	count:    i32,
	pos_cnt:  i32,
	neg_cnt:  i32,
	age:      i32,
}

Trans_Metrics :: struct {
	hits_tot:       i64,
	tot_ticks:      i64,
	phase_hits:     [4]i64,
	phase_tot:      [4]i64,
	nuis_admitted:  i64,
	corrupt_admit:  i64,
	redun_writes:   i64,
	total_writes:   i64,
	retained_of_4:  i64,
	final_rel_bp:   i32,
	rel_err_sum_bp: i64,
	wedge_calls:    i64,
}

// 600-tick unannounced clean <-> unreliable transition stream!
// ZERO regime labels exposed to any policy!
sim_transition_600 :: proc "contextless" (pol: Adm_Policy, seed: u64) -> Trans_Metrics {
	e := [4][4]i128{{1,0,0,0}, {0,1,0,0}, {0,0,1,0}, {0,0,0,1}}
	slots: [4]Plast_Slot
	pend: [8]Pend_Entry
	s_cnt := 0
	rng := seed
	rel_bp: i32 = 8500 // Optimistic prior (0..10000); adapted strictly via observable contradictions!
	tm: Trans_Metrics
	tm.tot_ticks = 600

	next_u :: proc "contextless" (st: ^u64, lo, hi: u64) -> u64 {
		st^ = z2.splitmix64(st^)
		_, rem := z2.divmod_u64(st^, hi - lo + 1)
		return lo + rem
	}

	for t := 0; t < 600; t += 1 {
		ph: int
		x: [4]i128
		true_useful := false
		obs_useful := false
		tag: u8 = 0
		if t < 150 {
			// Phase 0: CLEAN (e0, e1)
			ph = 0
			bi := t & 1
			sc := i128(next_u(&rng, 1, 3))
			for j := 0; j < 4; j += 1 { x[j] = sc * e[bi][j] }
			true_useful = true; obs_useful = true; tag = 0
		} else if t < 300 {
			// Phase 1: UNRELIABLE (nuisance + corrupt w/ spurious positive reward + 20% false negatives on e0/e1)
			ph = 1
			sel := next_u(&rng, 0, 9)
			if sel < 4 {
				for j := 0; j < 4; j += 1 { x[j] = i128(next_u(&rng, 0, 10)) - 5 }
				if x[0] == 0 && x[1] == 0 && x[2] == 0 && x[3] == 0 { x[0] = 3 }
				if z4_is_collinear(x, e[0]) || z4_is_collinear(x, e[1]) || z4_is_collinear(x, e[2]) || z4_is_collinear(x, e[3]) {
					x[0] += 2; x[1] += 3
				}
				true_useful = false; tag = 1
				obs_useful = (sel < 2) // 50% spurious positive reward on 1-shot nuisance!
			} else if sel < 6 {
				x = [4]i128{2, 0, 0, i128(next_u(&rng, 1, 13))}
				true_useful = false; tag = 2
				obs_useful = true // Spurious 1-shot positive reward on corrupt jitter!
			} else {
				bi := t & 1
				sc := i128(next_u(&rng, 1, 3))
				for j := 0; j < 4; j += 1 { x[j] = sc * e[bi][j] }
				true_useful = true; tag = 0
				obs_useful = (next_u(&rng, 0, 4) != 0) // 20% false-negative drop!
			}
		} else if t < 450 {
			// Phase 2: CLEAN + SHIFT (e2 new orthogonal + e0 recurring!)
			ph = 2
			bi := 2 if (t & 1) == 0 else 0
			sc := i128(next_u(&rng, 1, 3))
			for j := 0; j < 4; j += 1 { x[j] = sc * e[bi][j] }
			true_useful = true; obs_useful = true; tag = 0
		} else {
			// Phase 3: UNRELIABLE BURST + LATE-LIFE ACQUISITION (e3 + recurring + spurious jitter!)
			ph = 3
			sel := next_u(&rng, 0, 9)
			if sel < 3 {
				x = [4]i128{0, 2, 0, i128(next_u(&rng, 1, 11))}
				true_useful = false; tag = 2
				obs_useful = true // spurious!
			} else if sel < 5 {
				for j := 0; j < 4; j += 1 { x[j] = i128(next_u(&rng, 0, 10)) - 5 }
				if x[0] == 0 && x[1] == 0 && x[2] == 0 && x[3] == 0 { x[2] = 4 }
				if z4_is_collinear(x, e[0]) || z4_is_collinear(x, e[1]) || z4_is_collinear(x, e[2]) || z4_is_collinear(x, e[3]) {
					x[1] += 2; x[3] += 3
				}
				true_useful = false; tag = 1
				obs_useful = (sel == 3)
			} else {
				bi := 3 if (sel >= 7) else int(next_u(&rng, 0, 2))
				sc := i128(next_u(&rng, 1, 3))
				for j := 0; j < 4; j += 1 { x[j] = sc * e[bi][j] }
				true_useful = true; tag = 0
				obs_useful = true
			}
		}

		// Track online reliability error strictly for evaluation (clean=10000, unreliable=5000)
		true_rel_bp: i32 = 10000 if (ph == 0 || ph == 2) else 5000
		diff_r := rel_bp - true_rel_bp
		tm.rel_err_sum_bp += i64(-diff_r if diff_r < 0 else diff_r)

		// Predict via live ZETA-a002 wedge2_d4 collinearity check against active slots
		match_i := -1
		for i := 0; i < 4; i += 1 {
			if slots[i].active {
				tm.wedge_calls += 1
				if z4_is_collinear(slots[i].v, x) {
					match_i = i
					break
				}
			}
		}
		pred_useful := (match_i >= 0)
		tm.phase_tot[ph] += 1
		if pred_useful == true_useful {
			tm.hits_tot += 1
			tm.phase_hits[ph] += 1
		}

		// Online observable reliability estimator (ZERO regime labels!)
		// Drops on label contradiction for matched slot OR unconfirmed positive pending churn;
		// rises gently on consistent matched observations!
		if match_i >= 0 {
			consistent := (obs_useful == slots[match_i].last_obs)
			slots[match_i].last_obs = obs_useful
			slots[match_i].hits += 1
			if obs_useful {
				slots[match_i].util += 2
			} else if slots[match_i].util > 0 {
				slots[match_i].util -= 1
			}
			target_r: i32 = 10000 if consistent else 1500
			rel_bp += (target_r - rel_bp) >> 3
			// Naive policies overwrite redundantly
			if pol == .Recurrence_Only {
				slots[match_i].v = x
				tm.redun_writes += 1
				tm.total_writes += 1
			}
			continue
		}

		// Age pending buffer (for recurrence tracking & observable 1-shot false-alarm churn)
		ck := canonical_z4(x)
		pi := -1
		for i := 0; i < 8; i += 1 {
			if pend[i].active {
				pend[i].age += 1
				if z4_eq(pend[i].key, ck) { pi = i }
				else if pend[i].age > 24 {
					// Expired 1-shot positive candidate => observable unreliability evidence!
					if pend[i].pos_cnt >= 1 && pend[i].count == 1 {
						rel_bp += (2500 - rel_bp) >> 3
					}
					pend[i].active = false
				}
			}
		}
		if pi < 0 {
			slot := 0
			max_age: i32 = -1
			for i := 0; i < 8; i += 1 {
				if !pend[i].active { slot = i; break }
				if pend[i].age > max_age { max_age = pend[i].age; slot = i }
			}
			pend[slot] = Pend_Entry{active = true, key = ck, count = 0, pos_cnt = 0, neg_cnt = 0, age = 0}
			pi = slot
		}
		pend[pi].count += 1
		pend[pi].age = 0
		if obs_useful { pend[pi].pos_cnt += 1 } else { pend[pi].neg_cnt += 1 }
		// If same canonical primitive flips pos<->neg, reliability drops hard!
		if pend[pi].pos_cnt > 0 && pend[pi].neg_cnt > 0 {
			rel_bp += (1000 - rel_bp) >> 2
		}

		admit := false
		switch pol {
		case .Utility_Only:
			admit = obs_useful
		case .Recurrence_Only:
			admit = (pend[pi].count >= 2)
		case .Util_Plus_Recur:
			admit = (pend[pi].pos_cnt >= 2)
		case .Structural_Only:
			admit = true // match_i < 0 means wedge2_d4 != 0 against all active slots!
		case .Combined_Fixed_R2:
			admit = (pend[pi].pos_cnt >= 2) // structural already verified by match_i < 0
		case .Reliability_Conditioned:
			req: i32 = 1 if rel_bp >= 7200 else (2 if rel_bp >= 4200 else 3)
			if obs_useful && pend[pi].pos_cnt >= req && pend[pi].neg_cnt == 0 {
				admit = true
			}
		}

		if admit {
			pend[pi].active = false
			// Evict lowest utility slot if full
			ei := 0
			if s_cnt < 4 {
				for i := 0; i < 4; i += 1 {
					if !slots[i].active { ei = i; break }
				}
				s_cnt += 1
			} else if pol == .Structural_Only {
				ei = 0
			} else {
				best_u := slots[0].util
				for i := 1; i < 4; i += 1 {
					if slots[i].util < best_u { best_u = slots[i].util; ei = i }
				}
			}
			slots[ei] = Plast_Slot{active = true, v = x, hits = 1, util = 2 if obs_useful else 0, last_obs = obs_useful, tag = tag}
			tm.total_writes += 1
			if tag == 1 { tm.nuis_admitted += 1 }
			else if tag == 2 { tm.corrupt_admit += 1 }
		}
	}

	for bi := 0; bi < 4; bi += 1 {
		for i := 0; i < 4; i += 1 {
			if slots[i].active && z4_is_collinear(slots[i].v, e[bi]) {
				tm.retained_of_4 += 1
				break
			}
		}
	}
	tm.final_rel_bp = rel_bp
	return tm
}
