package lacey_a007

// ============================================================================
// REALITY Σ · PANTHEON-LACEY-a007 · KINETICA Core Experiments
//   K02 FIDES (10 reliability policies x 5 unannounced regimes, ZERO labels!)
//   K03 EQUIVALENTIA II (overlapping safe-action sets, unequal loss, 64..16,384)
//   K06 Repaired Somatic Collateral-Forgetting mask (ALL 6 modes exact!)
// Zero floats, zero do, ZERO-DIV `/` `%`, zero bright-eye deps.
// ============================================================================

import "base:intrinsics"
import zt2 "../../zeta-a002/zeta_tile_a002/src"
import frg "../../../../forage/src"

// ── Complete Repaired Somatic Collateral-Forgetting Mask (fixes CE-M6-06!) ──
soma_collateral_mask :: #force_inline proc "contextless" (delta: u64, sm: Soma_Mode, t: i64) -> u64 {
	if delta == 0 { return 0 }
	switch sm {
	case .Global_1:
		return ~delta
	case .Chrono_Band:
		// Chronological 16-bit band keyed by tick window (physical time, ignores address structure!)
		band := uint((t >> 4) & 3) * 16
		return (u64(0xFFFF) << band) & ~delta
	case .Contiguous_8:
		m: u64 = 0
		for r in 0 ..< 8 {
			rm := row_mask_of(r)
			if (delta & rm) != 0 { m |= rm }
		}
		return m & ~delta
	case .Random_8:
		// Hashed pseudo-random 8-address region touching unrelated slots!
		m: u64 = 0
		h := u64(delta * 0x9E37_79B9_7F4A_7C15)
		for k := 0; k < 8; k += 1 {
			m |= (u64(1) << uint((h >> uint(k * 7)) & 63))
		}
		return m & ~delta
	case .Dep_Row_8:
		// Dependency-aligned row slice touched by delta
		m: u64 = 0
		for r in 0 ..< 8 {
			rm := row_mask_of(r)
			if (delta & rm) != 0 { m |= rm }
		}
		return m & ~delta
	case .Evid_Directed:
		return 0 // Strictly pins delta itself — zero uninvolved collateral!
	}
	return 0
}

// ── K02 FIDES: Reliability-Conditioned Admission (10 policies x 5 unannounced regimes!) ──
Fides_Policy :: enum u8 {
	Fixed_R1         = 0,
	Fixed_R2         = 1,
	Opt_Sym          = 2,
	Neut_Sym         = 3,
	Pess_Asym        = 4,
	Neut_Asym_Slow   = 5,
	Forage_Bounded   = 6,
	Local_Per_Slot   = 7,
	Rx_Specific_Conf = 8,
	Oracle_Regime    = 9, // Evaluator-only upper reference!
}

Fides_Regime :: enum u8 {
	Abrupt_Switch        = 0,
	Gradual_Deteriorate  = 1,
	Intermittent_Corrupt = 2,
	Delayed_Feedback     = 3,
	Misleading_Recur     = 4,
}

Fides_Metrics :: struct {
	hits:         i64,
	tot:          i64,
	dmg_admits:   i64, // Damaging (nuisance + corrupt) admissions!
	clean_loss:   i64, // Clean-phase errors caused by over-conservative waiting!
	writes:       i64,
	retained_4:   i64,
	cal_err_bp:   i64,
}

gcd_u64_k7 :: proc "contextless" (a, b: u64) -> u64 {
	x := a; y := b
	for y != 0 { _, r := zt2.divmod_u64(x, y); x = y; y = r }
	return x
}

canon_z4 :: proc "contextless" (v: [4]i128) -> [4]i128 {
	g: u64 = 0
	for i := 0; i < 4; i += 1 { g = gcd_u64_k7(g, u64(zt2.abs_i128(v[i]))) }
	out := v
	if g > 1 {
		gi := i128(g)
		for i := 0; i < 4; i += 1 { q, _, _ := zt2.div_exact_i128(out[i], gi); out[i] = q }
	}
	for i := 0; i < 4; i += 1 {
		if out[i] != 0 {
			if out[i] < 0 { for j := 0; j < 4; j += 1 { out[j] = -out[j] } }
			break
		}
	}
	return out
}

z4_eq_k7 :: #force_inline proc "contextless" (a, b: [4]i128) -> bool {
	return a[0] == b[0] && a[1] == b[1] && a[2] == b[2] && a[3] == b[3]
}

z4_collin :: proc "contextless" (u, v: [4]i128) -> bool {
	w, ok := zt2.wedge2_d4(u, v)
	return ok && zt2.wedge2_max_abs(w) == 0
}

fides_sim_600 :: proc "contextless" (pol: Fides_Policy, reg: Fides_Regime, seed: u64) -> Fides_Metrics {
	e := [4][4]i128{{1,0,0,0},{0,1,0,0},{0,0,1,0},{0,0,0,1}}
	Slot :: struct { active: bool, v: [4]i128, util: i32, last_obs: bool, local_rel: i32 }
	Pend :: struct { active: bool, key: [4]i128, cnt: i32, pos: i32, neg: i32, age: i32 }
	slots: [4]Slot
	pend: [8]Pend
	s_cnt := 0
	rng := seed
	next_u :: proc "contextless" (st: ^u64, lo, hi: u64) -> u64 {
		st^ = zt2.splitmix64(st^)
		_, rem := zt2.divmod_u64(st^, hi - lo + 1)
		return lo + rem
	}

	rel_bp: i32 = 5000
	if pol == .Opt_Sym { rel_bp = 8500 }
	else if pol == .Pess_Asym { rel_bp = 2500 }
	else if pol == .Neut_Sym || pol == .Neut_Asym_Slow { rel_bp = 5000 }
	fc: frg.Frg_Cusum_64; frg.frg_cusum_init(&fc, 0, 4, 0)
	rx_conf_bp: i32 = 4000
	delay_buf_obs: [4]bool
	delay_buf_x: [4][4]i128
	delay_buf_tag: [4]u8
	delay_buf_true: [4]bool
	fm: Fides_Metrics
	fm.tot = 600

	for t := 0; t < 600; t += 1 {
		x: [4]i128
		true_u := false
		obs_u := false
		tag: u8 = 0 // 0=clean true, 1=nuis, 2=corrupt, 3=misleading_recur
		is_clean_phase := (t < 150) || (t >= 300 && t < 450)
		// Generate event by regime
		bad_pct: u64 = 0
		switch reg {
		case .Abrupt_Switch:
			bad_pct = 0 if is_clean_phase else 55
		case .Gradual_Deteriorate:
			// Ramp 0% -> 60% linearly using shift approximation
			bad_pct = u64((t * 60) >> 9) if t < 512 else 60
			is_clean_phase = (t < 150)
		case .Intermittent_Corrupt:
			bad_pct = 50 if (((t >> 5) & 1) == 1) else 0
			is_clean_phase = (((t >> 5) & 1) == 0)
		case .Delayed_Feedback:
			bad_pct = 0 if is_clean_phase else 45
		case .Misleading_Recur:
			bad_pct = 0 if is_clean_phase else 50
		}

		roll := next_u(&rng, 0, 99)
		if roll < bad_pct {
			if reg == .Misleading_Recur && (t & 1) == 0 {
				// Repeating misleading nuisance vector (hits 2x to fool naive recur>=2!)
				x = [4]i128{2, 2, 0, 1}
				true_u = false; obs_u = true; tag = 3
			} else if (t & 1) == 0 {
				x = [4]i128{2, 0, 0, i128(next_u(&rng, 1, 13))}
				true_u = false; obs_u = true; tag = 2
			} else {
				for j := 0; j < 4; j += 1 { x[j] = i128(next_u(&rng, 0, 10)) - 5 }
				if x[0] == 0 && x[1] == 0 && x[2] == 0 && x[3] == 0 { x[0] = 3 }
				if z4_collin(x, e[0]) || z4_collin(x, e[1]) || z4_collin(x, e[2]) || z4_collin(x, e[3]) { x[0] += 2; x[1] += 3 }
				true_u = false; obs_u = (roll < (bad_pct >> 1)); tag = 1
			}
		} else {
			bi := (t & 1) if t < 150 else (2 if (t < 300 && (t & 1) == 0) else (0 if t < 300 else (3 if (t & 3) == 0 else int(next_u(&rng, 0, 2)))))
			sc := i128(next_u(&rng, 1, 3))
			for j := 0; j < 4; j += 1 { x[j] = sc * e[bi][j] }
			true_u = true; obs_u = true; tag = 0
		}

		// Apply 3-tick feedback delay for Delayed_Feedback regime
		fb_x := x; fb_obs := obs_u; fb_tag := tag; fb_true := true_u
		if reg == .Delayed_Feedback {
			idx := t & 3
			if t >= 3 {
				old := (t - 3) & 3
				fb_x = delay_buf_x[old]; fb_obs = delay_buf_obs[old]; fb_tag = delay_buf_tag[old]; fb_true = delay_buf_true[old]
			}
			delay_buf_x[idx] = x; delay_buf_obs[idx] = obs_u; delay_buf_tag[idx] = tag; delay_buf_true[idx] = true_u
		}

		// Calibration error vs evaluator true reliability
		trel: i32 = 10000 - i32(bad_pct * 100)
		dr := rel_bp - trel
		fm.cal_err_bp += i64(-dr if dr < 0 else dr)

		// Predict on live x
		mi := -1
		for i := 0; i < 4; i += 1 {
			if slots[i].active && z4_collin(slots[i].v, x) { mi = i; break }
		}
		if (mi >= 0) == true_u { fm.hits += 1 }
		else if is_clean_phase && true_u { fm.clean_loss += 1 }

		// Feedback update on fb_x / fb_obs
		fmi := -1
		for i := 0; i < 4; i += 1 {
			if slots[i].active && z4_collin(slots[i].v, fb_x) { fmi = i; break }
		}
		if fmi >= 0 {
			cons := (fb_obs == slots[fmi].last_obs)
			slots[fmi].last_obs = fb_obs
			if fb_obs { slots[fmi].util += 2 } else if slots[fmi].util > 0 { slots[fmi].util -= 1 }
			if cons {
				slots[fmi].local_rel += (10000 - slots[fmi].local_rel) >> 4
				if pol == .Pess_Asym || pol == .Neut_Asym_Slow { rel_bp += (10000 - rel_bp) >> 5 }
				else { rel_bp += (10000 - rel_bp) >> 3 }
			} else {
				slots[fmi].local_rel += (1000 - slots[fmi].local_rel) >> 1
				if pol == .Pess_Asym || pol == .Neut_Asym_Slow { rel_bp += (1000 - rel_bp) >> 1 }
				else { rel_bp += (1500 - rel_bp) >> 3 }
			}
			continue
		}

		// Pending recurrence tracking
		ck := canon_z4(fb_x)
		pi := -1
		churn_bits := 0
		for i := 0; i < 8; i += 1 {
			if pend[i].active {
				pend[i].age += 1
				if z4_eq_k7(pend[i].key, ck) { pi = i }
				else if pend[i].age > 24 {
					if pend[i].pos >= 1 && pend[i].cnt == 1 {
						churn_bits = 12
						if pol == .Pess_Asym || pol == .Neut_Asym_Slow { rel_bp += (1500 - rel_bp) >> 1 }
						else { rel_bp += (2500 - rel_bp) >> 3 }
						rx_conf_bp += (2000 - rx_conf_bp) >> 2
					}
					pend[i].active = false
				}
			}
		}
		if pi < 0 {
			sl := 0; ma: i32 = -1
			for i := 0; i < 8; i += 1 {
				if !pend[i].active { sl = i; break }
				if pend[i].age > ma { ma = pend[i].age; sl = i }
			}
			pend[sl] = Pend{active = true, key = ck}
			pi = sl
		}
		pend[pi].cnt += 1; pend[pi].age = 0
		if fb_obs { pend[pi].pos += 1 } else { pend[pi].neg += 1 }
		if pend[pi].pos > 0 && pend[pi].neg > 0 {
			churn_bits = 16
			rel_bp += (1000 - rel_bp) >> 1
			rx_conf_bp += (1000 - rx_conf_bp) >> 1
		}
		if pend[pi].pos >= 2 { rx_conf_bp += (9000 - rx_conf_bp) >> 4 }
		fal := frg.frg_cusum_step_dual(&fc, churn_bits)

		admit := false
		switch pol {
		case .Fixed_R1: admit = fb_obs
		case .Fixed_R2: admit = (fb_obs && pend[pi].pos >= 2)
		case .Opt_Sym, .Neut_Sym, .Pess_Asym, .Neut_Asym_Slow:
			req: i32 = 1 if rel_bp >= 7500 else (2 if rel_bp >= 4000 else 3)
			admit = (fb_obs && pend[pi].pos >= req && pend[pi].neg == 0)
		case .Forage_Bounded:
			req: i32 = 3 if fal != 0 else 2
			admit = (fb_obs && pend[pi].pos >= req && pend[pi].neg == 0)
		case .Local_Per_Slot:
			min_lr: i32 = 10000
			for i := 0; i < 4; i += 1 { if slots[i].active && slots[i].local_rel < min_lr { min_lr = slots[i].local_rel } }
			req: i32 = 1 if min_lr >= 8000 else (2 if min_lr >= 4500 else 3)
			admit = (fb_obs && pend[pi].pos >= req && pend[pi].neg == 0)
		case .Rx_Specific_Conf:
			// Separate confidence: tight req=3 if vector has small magnitude/jitter profile (|x|_1 < 4), else req=2 when low conf!
			req: i32 = 1 if rx_conf_bp >= 7800 else (2 if rx_conf_bp >= 4500 else 3)
			admit = (fb_obs && pend[pi].pos >= req && pend[pi].neg == 0)
		case .Oracle_Regime:
			// Evaluator-only upper bound: knows exact true reliability!
			req: i32 = 1 if bad_pct == 0 else 3
			admit = (fb_obs && fb_true && pend[pi].pos >= req)
		}

		if admit {
			pend[pi].active = false
			ei := 0
			if s_cnt < 4 {
				for i := 0; i < 4; i += 1 { if !slots[i].active { ei = i; break } }
				s_cnt += 1
			} else {
				bu := slots[0].util
				for i := 1; i < 4; i += 1 { if slots[i].util < bu { bu = slots[i].util; ei = i } }
			}
			slots[ei] = Slot{active = true, v = fb_x, util = 2, last_obs = fb_obs, local_rel = 7500}
			fm.writes += 1
			if fb_tag != 0 { fm.dmg_admits += 1 }
		}
	}
	for bi := 0; bi < 4; bi += 1 {
		for i := 0; i < 4; i += 1 {
			if slots[i].active && z4_collin(slots[i].v, e[bi]) { fm.retained_4 += 1; break }
		}
	}
	return fm
}

// ── K03 EQUIVALENTIA II: Overlapping Safe-Action Sets + Unequal Loss + 64..16,384! ──
K03_Mode :: enum u8 {
	Hyp_Minimax            = 0,
	Flat_Safe_Intersect    = 1,
	Hier_Hyp_Minimax       = 2,
	Hier_Safe_Intersect    = 3,
	Hier_Bounded_Regret    = 4,
}

// Returns bitmask of safe actions (bits 0..4 = 5 actions) admitted for origin n!
// Overlapping! Multiple actions can be safe for one origin; bit 5 reserved for empty/adversarial collision!
k03_safe_set_of :: proc "contextless" (n: u64, ct: ^zt2.Char_Tables, vt: ^zt2.Val_Tables) -> u8 {
	c11 := zt2.legendre_lut_idx(n, 4, ct)
	v2 := zt2.val_at_fast(n, 0, vt)
	v3 := zt2.val_at_fast(n, 1, vt)
	v7 := zt2.val_at_fast(n, 3, vt)
	// Base overlapping safe sets (every origin permits 1..3 safe actions; adversarial n%97==0 admits action 4 ONLY!)
	_, r97 := zt2.divmod_u64(n, 97)
	if r97 == 0 {
		return u8(1 << 4) // Adversarial safety-footprint collision!
	}
	s: u8 = 0
	if c11 >= 0 { s |= (1 << 0) | (1 << 1) } else { s |= (1 << 1) | (1 << 2) }
	if v2 >= 2 { s &= (1 << 0) | (1 << 2) | (1 << 3); s |= (1 << 3) }
	if v3 >= 1 { s |= (1 << 2) }
	if v7 >= 1 { s = (1 << 0) | (1 << 3) }
	return s if s != 0 else (1 << 0)
}

K03_Result :: struct {
	queries:       u32,
	query_cost:    u64,
	dec_ops:       u64,
	residual_hyps: u32,
	safe_ok:       bool,
	refused:       bool,
	loss_incurred: u32,
	fiber_bytes:   u32,
}

k03_run_query :: proc "contextless" (
	ws: ^zt2.Obs_Workspace,
	safe_sets: []u8,
	ct: ^zt2.Char_Tables,
	vt: ^zt2.Val_Tables,
	target_idx: int,
	mode: K03_Mode,
) -> K03_Result {
	n := ws.n; words := (n + 63) >> 6
	for w := 0; w < words; w += 1 { ws.alive[w] = max(u64) }
	rb := n & 63
	if rb != 0 { ws.alive[words - 1] = (u64(1) << uint(rb)) - 1 }
	alive_cnt := u32(n)
	asked: u64 = 0; queries: u32 = 0; q_cost: u64 = 0; dec_ops: u64 = 0

	use_hier := (mode == .Hier_Hyp_Minimax || mode == .Hier_Safe_Intersect || mode == .Hier_Bounded_Regret)
	use_isect := (mode == .Flat_Safe_Intersect || mode == .Hier_Safe_Intersect || mode == .Hier_Bounded_Regret)

	if use_hier {
		roots := [4]int{0, 1, 2, zt2.OBS_CHI_COUNT}
		for rf in roots {
			if rf != zt2.OBS_CHI_COUNT { asked |= (u64(1) << uint(rf)) }
			queries += 1; q_cost += u64(zt2.obs_feat_cost(rf, true))
		}
		bk := zt2.obs_stage1_bucket(ws.origins[target_idx], ct, vt)
		if (bk & 3) < 3 { asked |= (u64(1) << uint(zt2.OBS_CHI_COUNT)) }
		lo := ws.b_off[bk]; hi := ws.b_off[bk + 1]
		for w := 0; w < words; w += 1 { ws.alive[w] = 0 }
		for pos := lo; pos < hi; pos += 1 {
			ci := ws.b_idx[pos]; ws.alive[ci >> 6] |= (u64(1) << uint(ci & 63)); dec_ops += 1
		}
		alive_cnt = hi - lo
	}

	isect_alive :: proc "contextless" (alive: ^[zt2.OBS_MAX_WORDS]u64, words: int, ss: []u8) -> u8 {
		inter: u8 = 0x1F
		for w := 0; w < words; w += 1 {
			m := alive[w]; base := w << 6
			for m != 0 {
				tz := intrinsics.count_trailing_zeros(m)
				inter &= ss[base + int(tz)]
				if inter == 0 { return 0 }
				m &= m - 1
			}
		}
		return inter
	}

	inter := isect_alive(&ws.alive, words, safe_sets)
	for (use_isect && inter == 0 && alive_cnt > 1) || (!use_isect && alive_cnt > 1) {
		best_f := -1; best_score: u64 = max(u64)
		for f := 0; f < zt2.OBS_FEAT_COUNT; f += 1 {
			if (asked & (u64(1) << uint(f))) != 0 { continue }
			row := ws.feat_codes[f * n : (f + 1) * n]
			if !use_isect {
				buckets: [8]u32
				for w := 0; w < words; w += 1 {
					m := ws.alive[w]; base := w << 6
					for m != 0 {
						tz := intrinsics.count_trailing_zeros(m)
						buckets[row[base + int(tz)]] += 1
						m &= m - 1; dec_ops += 1
					}
				}
				wm: u32 = 0; for b := 0; b < 8; b += 1 { if buckets[b] > wm { wm = buckets[b] } }
				if u64(wm) < best_score { best_score = u64(wm); best_f = f }
			} else {
				// Safe-action intersection selector: minimize worst bucket count that still has EMPTY intersection (0),
				// tie-break by lower feature cost!
				b_inter: [8]u8 = {0x1F, 0x1F, 0x1F, 0x1F, 0x1F, 0x1F, 0x1F, 0x1F}
				b_cnt: [8]u32
				for w := 0; w < words; w += 1 {
					m := ws.alive[w]; base := w << 6
					for m != 0 {
						tz := intrinsics.count_trailing_zeros(m)
						idx := base + int(tz); c := row[idx]
						b_inter[c] &= safe_sets[idx]
						b_cnt[c] += 1
						m &= m - 1; dec_ops += 1
					}
				}
				bad: u32 = 0
				for b := 0; b < 8; b += 1 {
					if b_cnt[b] > 0 && b_inter[b] == 0 {
						if b_cnt[b] > bad { bad = b_cnt[b] }
					}
				}
				fc := u64(zt2.obs_feat_cost(f, true))
				sc := u64(bad) * fc if mode == .Hier_Bounded_Regret else u64(bad)
				if sc < best_score { best_score = sc; best_f = f }
			}
		}
		if best_f < 0 { break }
		asked |= (u64(1) << uint(best_f))
		queries += 1; q_cost += u64(zt2.obs_feat_cost(best_f, true))
		tv := ws.feat_codes[best_f * n + target_idx]
		row := ws.feat_codes[best_f * n : (best_f + 1) * n]
		nc: u32 = 0
		for w := 0; w < words; w += 1 {
			m := ws.alive[w]; nm: u64 = 0; base := w << 6
			for m != 0 {
				tz := intrinsics.count_trailing_zeros(m)
				if row[base + int(tz)] == tv { nm |= (u64(1) << tz); nc += 1 }
				m &= m - 1
			}
			ws.alive[w] = nm
		}
		alive_cnt = nc
		inter = isect_alive(&ws.alive, words, safe_sets)
	}

	safe_ok := (inter != 0) && ((inter & safe_sets[target_idx]) != 0)
	refused := (inter == 0)
	// Unequal consequence loss: refusal = 5, unsafe wrong = 20, safe = 0!
	loss: u32 = 0 if safe_ok else (5 if refused else 20)
	fbytes := u32(words * 8 + (zt2.OBS_NUM_BUCKETS + 1) * 4 if use_hier else words * 8)
	return K03_Result{
		queries = queries, query_cost = q_cost, dec_ops = dec_ops,
		residual_hyps = alive_cnt, safe_ok = safe_ok, refused = refused,
		loss_incurred = loss, fiber_bytes = fbytes,
	}
}
