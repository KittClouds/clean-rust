package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import frg "../src"

// Self-contained zero-float, zero-div-kernel Tile 10 FORAGE-OMEGA-V2 frontier suite.
// Ports all verified Python hillclimb winners:
//   HC1: Post-slow-alarm settle dwell (dwell_16) on 512t linear ramp
//   HC2: Multi-pin adversarial sensor jamming (1, 2, 4 stuck pins) + quarantine ablation
//   HC3: Scale & Shannon frontier (K=16, 32, 64 across 0/10/15/20% noise + 15/16 early stop)
//   HC4: Coupled T9 x T10 64-world DAG interventional minimax-halving (4-DAG & 8-DAG)

gen_sigs_v2 :: proc(r: ^frg.Frg_Rng, k_hyp, n_addr: int, out: []u64) {
	mask := (~u64(0)) if n_addr >= 64 else ((u64(1) << uint(n_addr)) - 1)
	cnt := 0
	for cnt < k_hyp {
		s := frg.frg_rng_u64(r) & mask
		dup := false
		for i in 0 ..< cnt {
			if out[i] == s { dup = true; break }
		}
		if !dup {
			out[cnt] = s
			cnt += 1
		}
	}
}

rank_top_balanced :: proc(sigs: []u64, n_hyp, n_addr: int, out_idx: []int) {
	half := n_hyp / 2
	score: [64]int
	for a in 0 ..< n_addr {
		ones := 0
		bit := u64(1) << uint(a)
		for h in 0 ..< n_hyp {
			if (sigs[h] & bit) != 0 { ones += 1 }
		}
		d := ones - half; if d < 0 { d = -d }
		score[a] = d
		out_idx[a] = a
	}
	for i in 0 ..< n_addr {
		for j := i + 1; j < n_addr; j += 1 {
			if score[out_idx[j]] < score[out_idx[i]] || (score[out_idx[j]] == score[out_idx[i]] && out_idx[j] < out_idx[i]) {
				out_idx[i], out_idx[j] = out_idx[j], out_idx[i]
			}
		}
	}
}

run_jam_trial :: proc(
	r:           ^frg.Frg_Rng,
	sigs:        []u64,
	n_hyp:       int,
	n_addr:      int,
	budget:      int,
	noise_pct:   int,
	mode:        int, // 0=hard, 1=soft_nodiv, 2=soft_div, 3=soft_div_quar
	stuck_mask:  u64,
	div_shift:   uint,
	quar_thresh: i32,
) -> int {
	h_true := int(frg.frg_rng_u64(r) % u64(n_hyp))
	tsig := sigs[h_true]
	miss: [64]i32
	visits: [64]i32
	obs_sum: [64]i32
	quar: [64]u8
	mu_q8 := i32((noise_pct * 64 * 256) / 100)
	pen_q12 := frg.frg_pen_q12_from_mu(mu_q8)

	for _ in 0 ..< budget {
		a := frg.frg_soft_minimax_pick(
			sigs, miss[:], visits[:], quar[:], n_hyp, n_addr, pen_q12, div_shift,
			mode == 0, mode >= 2, mode == 3,
		)
		bit := u64(1) << uint(a)
		y := (tsig >> uint(a)) & 1
		if (stuck_mask & bit) != 0 {
			y ~= 1
		} else if noise_pct > 0 && frg.frg_rng_pct(r, noise_pct) {
			y ~= 1
		}
		visits[a] += 1
		obs_sum[a] += i32(y)
		if mode == 3 {
			frg.frg_quarantine_update(sigs, miss[:], visits[:], obs_sum[:], quar[:], n_hyp, a, quar_thresh)
		}
		for h in 0 ..< n_hyp {
			hb: u64 = 1 if (sigs[h] & bit) != 0 else 0
			if hb != y { miss[h] += 1 }
		}
	}
	bh := 0
	for h in 1 ..< n_hyp {
		if miss[h] < miss[bh] { bh = h }
	}
	return 1 if bh == h_true else 0
}

// ---------- HC4: 64-world binary SCM DAG evaluator (root + endogenous interventions) ----------
eval_dag_world :: proc "contextless" (dag_id, u_bit, intv_x, intv_m: int) -> (x, m, y: int) {
	x = u_bit if intv_x < 0 else intv_x
	if intv_m >= 0 {
		m = intv_m
	} else if dag_id == 1 || dag_id == 2 || dag_id == 4 || dag_id == 5 {
		m = x
	} else {
		m = u_bit
	}
	switch dag_id {
	case 0: y = u_bit
	case 1: y = x
	case 2: y = m
	case 3: y = m
	case 4: y = x | m
	case 5: y = x & m
	case 6: y = x | m
	case:   y = x & m
	}
	return
}

dag_sig_64w :: proc "contextless" (dag_id, intv_x, intv_m: int) -> (m_sum, y_sum: int) {
	for w in 0 ..< 64 {
		_, m, y := eval_dag_world(dag_id, w & 1, intv_x, intv_m)
		m_sum += m
		y_sum += y
	}
	return
}

DAG_ACT_X := [6]int{1, 0, -1, -1, 1, 0}
DAG_ACT_M := [6]int{-1, -1, 1, 0, 0, 1}

dag_joint_entry :: proc "contextless" (clean4: [4]int, oi: int, noise_pct: int) -> (p_q16: i64, nll_q12: i64) {
	p_f: i64 = i64(noise_pct)
	q_f: i64 = 100 - p_f
	// Exact integer probability scaled by 64 * 10000 = 640000
	om := oi >> 1
	oy := oi & 1
	acc: i64 = 0
	for ci in 0 ..< 4 {
		c := i64(clean4[ci])
		if c == 0 { continue }
		cm := ci >> 1
		cy := ci & 1
		pm := q_f if cm == om else p_f
		py := q_f if cy == oy else p_f
		acc += c * pm * py
	}
	// Map exact (noise_pct, acc) to Q16 probability and Q12 -log2(p) ROM (zero float, zero div in hot loop!)
	switch noise_pct {
	case 0:
		if acc == 640000 { return 65536, 0 }
		if acc == 320000 { return 32768, 4096 }
		return 0, 32768
	case 10:
		if acc == 518400 { return 53084, 1245 }
		if acc == 288000 { return 29491, 4719 }
		if acc == 262400 { return 26870, 5269 }
		if acc == 57600  { return 5898,  14229 }
		if acc == 32000  { return 3277,  17703 }
		return 655, 27213
	case 15:
		if acc == 462400 { return 47350, 1921 }
		if acc == 272000 { return 27853, 5056 }
		if acc == 238400 { return 24412, 5836 }
		if acc == 81600  { return 8356,  12171 }
		if acc == 48000  { return 4915,  15307 }
		return 1475, 22421
	case:
		if acc == 409600 { return 41943, 2637 }
		if acc == 256000 { return 26214, 5415 }
		if acc == 217600 { return 22282, 6375 }
		if acc == 102400 { return 10486, 10829 }
		if acc == 64000  { return 6554,  13607 }
		return 2621, 19021
	}
}

dag_minimax_depth :: proc "contextless" (tbl: ^[8][6]int, alive_mask: u8, n_dags: int) -> int {
	cnt := 0
	for d in 0 ..< n_dags { if (alive_mask & (u8(1) << uint(d))) != 0 { cnt += 1 } }
	if cnt <= 1 { return 0 }
	best := 99
	for ai in 0 ..< 6 {
		bmask: [9]u8
		bvals: [9]int
		nb := 0
		for d in 0 ..< n_dags {
			bit := u8(1) << uint(d)
			if (alive_mask & bit) == 0 { continue }
			v := tbl[d][ai]
			found := -1
			for bi in 0 ..< nb { if bvals[bi] == v { found = bi; break } }
			if found < 0 { found = nb; bvals[nb] = v; bmask[nb] = 0; nb += 1 }
			bmask[found] |= bit
		}
		if nb <= 1 { continue }
		worst := 0
		for bi in 0 ..< nb {
			sub := dag_minimax_depth(tbl, bmask[bi], n_dags)
			if sub > worst { worst = sub }
		}
		if worst + 1 < best { best = worst + 1 }
	}
	return best
}

main :: proc() {
	args := os.args
	out_dir := args[1] if len(args) >= 2 else "."
	if !os.exists(out_dir) { _ = os.make_directory_all(out_dir) }

	// ---------------- HC1: 512t Linear Ramp Settle Dwell ----------------
	t0 := time.now()
	dwell_cfg := [5]u8{0, 0, 8, 16, 32}
	relock_cfg := [5]u8{0, 1, 1, 1, 1}
	hc1_alarms_x10: [5]int; hc1_late: [5]int; hc1_err_q8: [5]int; hc1_fp34: [5]int; hc1_det46: [5]int
	for ci in 0 ..< 5 {
		atot := 0; late := 0; etot := 0; fp34 := 0; d46 := 0
		for tr in 0 ..< 30 {
			r := frg.frg_rng_seed(u64(30000 + tr))
			cd: frg.Frg_Cusum_64
			frg.frg_cusum_init(&cd, i32((2 * 64 * 256) / 100), dwell_cfg[ci], relock_cfg[ci])
			gl := 0
			for t in 0 ..< 512 {
				p := 2 + (t * 32) / 512
				e := frg.frg_pop64(frg.frg_rng_noise_word64(&r, p))
				al := frg.frg_cusum_step_dual(&cd, e)
				if al != 0 { atot += 1; if t >= 350 { gl = 1 } }
				if t == 511 {
					tq := i32((p * 64 * 256) / 100)
					df := cd.mu_q8 - tq; if df < 0 { df = -df }
					etot += int(df)
				}
			}
			late += gl
			r2 := frg.frg_rng_seed(u64(31000 + tr))
			frg.frg_cusum_init(&cd, i32((2 * 64 * 256) / 100), dwell_cfg[ci], relock_cfg[ci])
			for t in 0 ..< 512 {
				p := 2 + (t * 32) / 512
				e := frg.frg_pop64(frg.frg_rng_noise_word64(&r2, p))
				_ = frg.frg_cusum_step_dual(&cd, e)
			}
			fp := 0
			for _ in 0 ..< 100 {
				e := frg.frg_pop64(frg.frg_rng_noise_word64(&r2, 34))
				if frg.frg_cusum_step_dual(&cd, e) != 0 { fp = 1 }
			}
			fp34 += fp
			dt := 0
			for _ in 0 ..< 64 {
				e := frg.frg_pop64(frg.frg_rng_noise_word64(&r2, 46))
				if frg.frg_cusum_step_dual(&cd, e) != 0 { dt = 1 }
			}
			d46 += dt
		}
		hc1_alarms_x10[ci] = (atot * 10) / 30
		hc1_late[ci] = late
		hc1_err_q8[ci] = etot / 30
		hc1_fp34[ci] = fp34
		hc1_det46[ci] = d46
	}
	ns_hc1 := u64(time.duration_nanoseconds(time.since(t0)))

	// ---------------- HC2: Multi-Pin Jamming (1, 2, 4 stuck pins) ----------------
	t1 := time.now()
	ks := [3]int{1, 2, 4}
	hc2_res: [3][4]int
	sigs16: [16]u64; ranked: [64]int
	for ki in 0 ..< 3 {
		k_st := ks[ki]
		for md in 0 ..< 4 {
			ok := 0
			for tr in 0 ..< 120 {
				r := frg.frg_rng_seed(u64(70000 + k_st * 1000 + tr))
				gen_sigs_v2(&r, 16, 32, sigs16[:])
				rank_top_balanced(sigs16[:], 16, 32, ranked[:])
				sm: u64 = 0; for j in 0 ..< k_st { sm |= u64(1) << uint(ranked[j]) }
				ok += run_jam_trial(&r, sigs16[:], 16, 32, 20, 10, md, sm, 11, 2)
			}
			hc2_res[ki][md] = ok
		}
	}
	qt_res: [3][3]int // [qt_idx][clean0, clean15, jam4_n10]
	for qti in 0 ..< 3 {
		qt := i32(qti + 1)
		for tr in 0 ..< 100 {
			r := frg.frg_rng_seed(u64(75000 + int(qt) * 100 + tr))
			gen_sigs_v2(&r, 16, 32, sigs16[:])
			qt_res[qti][0] += run_jam_trial(&r, sigs16[:], 16, 32, 16, 0, 3, 0, 11, qt)
			r = frg.frg_rng_seed(u64(75000 + int(qt) * 100 + tr))
			gen_sigs_v2(&r, 16, 32, sigs16[:])
			qt_res[qti][1] += run_jam_trial(&r, sigs16[:], 16, 32, 20, 15, 3, 0, 11, qt)
			r = frg.frg_rng_seed(u64(75000 + int(qt) * 100 + tr))
			gen_sigs_v2(&r, 16, 32, sigs16[:])
			rank_top_balanced(sigs16[:], 16, 32, ranked[:])
			sm: u64 = 0; for j in 0 ..< 4 { sm |= u64(1) << uint(ranked[j]) }
			qt_res[qti][2] += run_jam_trial(&r, sigs16[:], 16, 32, 20, 10, 3, sm, 11, qt)
		}
	}
	ns_hc2 := u64(time.duration_nanoseconds(time.since(t1)))

	// ---------------- HC3: Scale & Shannon Frontier (K=16, 32, 64) ----------------
	t2 := time.now()
	k_list := [3]int{16, 32, 64}
	n_list := [4]int{0, 10, 15, 20}
	shannon_tbl := [3][4]int{{4, 8, 11, 15}, {5, 10, 13, 18}, {6, 12, 16, 22}}
	budget_tbl  := [3][4]int{{8, 13, 18, 24}, {9, 16, 21, 29}, {10, 20, 26, 36}}
	hc3_full: [3][4]int; hc3_es: [3][4]int; hc3_qx10: [3][4]int
	sigs64: [64]u64
	for ki in 0 ..< 3 {
		kh := k_list[ki]
		na := 48 if kh == 64 else 32
		for ni in 0 ..< 4 {
			np := n_list[ni]
			b := budget_tbl[ki][ni]
			mu_q8 := i32((np * 64 * 256) / 100)
			pen_q12 := frg.frg_pen_q12_from_mu(mu_q8)
			ok_f := 0; ok_e := 0; q_sum := 0
			for tr in 0 ..< 60 {
				r := frg.frg_rng_seed(u64(90000 + kh * 1000 + np * 100 + tr))
				gen_sigs_v2(&r, kh, na, sigs64[:kh])
				h_true := int(frg.frg_rng_u64(&r) % u64(kh))
				tsig := sigs64[h_true]
				miss: [64]i32; vis: [64]i32; quar: [64]u8
				stopped := false
				for step in 0 ..< b {
					a := frg.frg_soft_minimax_pick(sigs64[:kh], miss[:], vis[:], quar[:], kh, na, pen_q12, 10, false, true, false)
					bit := u64(1) << uint(a)
					y := (tsig >> uint(a)) & 1
					if np > 0 && frg.frg_rng_pct(&r, np) { y ~= 1 }
					vis[a] += 1
					for h in 0 ..< kh { if (u64(1) if (sigs64[h] & bit) != 0 else u64(0)) != y { miss[h] += 1 } }
					if !stopped {
						mm := miss[0]; for h in 1 ..< kh { if miss[h] < mm { mm = miss[h] } }
						wtot: i64 = 0; wmax: i64 = 0; bh_es := 0
						for h in 0 ..< kh {
							w := i64(frg.frg_pow2_neg_q16(i64(miss[h] - mm) * pen_q12))
							wtot += w
							if w > wmax { wmax = w; bh_es = h }
						}
						if (wmax << 4) >= wtot * 15 {
							stopped = true; q_sum += step + 1
							if bh_es == h_true { ok_e += 1 }
						}
					}
				}
				bh := 0; for h in 1 ..< kh { if miss[h] < miss[bh] { bh = h } }
				if bh == h_true { ok_f += 1 }
				if !stopped { q_sum += b; if bh == h_true { ok_e += 1 } }
			}
			hc3_full[ki][ni] = ok_f; hc3_es[ki][ni] = ok_e; hc3_qx10[ki][ni] = (q_sum * 10) / 60
		}
	}
	ns_hc3 := u64(time.duration_nanoseconds(time.since(t2)))

	// ---------------- HC4: Coupled T9 x T10 64-World DAG Planner ----------------
	t3 := time.now()
	om0, oy0 := dag_sig_64w(0, -1, -1)
	obs_all_eq := true
	for d in 1 ..< 8 {
		om, oy := dag_sig_64w(d, -1, -1)
		if om != om0 || oy != oy0 { obs_all_eq = false }
	}
	tbl: [8][6]int
	for d in 0 ..< 8 {
		for ai in 0 ..< 6 {
			ms, ys := dag_sig_64w(d, DAG_ACT_X[ai], DAG_ACT_M[ai])
			tbl[d][ai] = (ms << 8) | ys
		}
	}
	exact4_depth := dag_minimax_depth(&tbl, 0x0F, 4)
	exact8_depth := dag_minimax_depth(&tbl, 0xFF, 8)
	clean_cnt: [8][6][4]int
	for d in 0 ..< 8 {
		for ai in 0 ..< 6 {
			for w in 0 ..< 64 {
				_, cm, cy := eval_dag_world(d, w & 1, DAG_ACT_X[ai], DAG_ACT_M[ai])
				clean_cnt[d][ai][(cm << 1) | cy] += 1
			}
		}
	}
	dag_noisy_rej: [2][4]int
	dag_noisy_tv:  [2][4]int
	for di in 0 ..< 2 {
		n_dags := 4 if di == 0 else 8
		budget := 16 if di == 0 else 28
		for ni in 0 ..< 4 {
			np := n_list[ni]
			jp: [8][6][4]i64
			jn: [8][6][4]i64
			for d in 0 ..< n_dags {
				for ai in 0 ..< 6 {
					for oi in 0 ..< 4 {
						jp[d][ai][oi], jn[d][ai][oi] = dag_joint_entry(clean_cnt[d][ai], oi, np)
					}
				}
			}
			tv: [6][8][8]i64
			for ai in 0 ..< 6 {
				for d1 in 0 ..< n_dags {
					for d2 in d1 + 1 ..< n_dags {
						s: i64 = 0
						for oi in 0 ..< 4 {
							df := jp[d1][ai][oi] - jp[d2][ai][oi]
							if df < 0 { df = -df }
							s += df
						}
						tv[ai][d1][d2] = s
					}
				}
			}
			ok_r := 0; ok_t := 0
			for tr in 0 ..< 80 {
				// Rejected baseline: marginal minimax outcome mass (aleatoric U coin-flip trap!)
				r := frg.frg_rng_seed(u64(95000 + n_dags * 1000 + np * 100 + tr))
				d_true := tr % n_dags
				nll: [8]i64
				for _ in 0 ..< budget {
					min_n := nll[0]; for d in 1 ..< n_dags { if nll[d] < min_n { min_n = nll[d] } }
					ws: [8]i64
					for d in 0 ..< n_dags { ws[d] = i64(frg.frg_pow2_neg_q16(nll[d] - min_n)) }
					best_a := 0; best_sc := i64(1) << 60
					for ai in 0 ..< 6 {
						worst_out: i64 = 0
						for oi in 0 ..< 4 {
							mass: i64 = 0
							for d in 0 ..< n_dags { mass += ws[d] * jp[d][ai][oi] }
							if mass > worst_out { worst_out = mass }
						}
						if worst_out < best_sc { best_sc = worst_out; best_a = ai }
					}
					u := int(frg.frg_rng_u64(&r) & 1)
					_, m, y := eval_dag_world(d_true, u, DAG_ACT_X[best_a], DAG_ACT_M[best_a])
					if np > 0 && frg.frg_rng_pct(&r, np) { m ~= 1 }
					if np > 0 && frg.frg_rng_pct(&r, np) { y ~= 1 }
					oi := (m << 1) | y
					for d in 0 ..< n_dags { nll[d] += jn[d][best_a][oi] }
				}
				bh := 0; for d in 1 ..< n_dags { if nll[d] < nll[bh] { bh = d } }
				if bh == d_true { ok_r += 1 }

				// Winner: zero-div pairwise TV-separation kernel!
				r = frg.frg_rng_seed(u64(95000 + n_dags * 1000 + np * 100 + tr))
				nll = {}
				for _ in 0 ..< budget {
					min_n := nll[0]; for d in 1 ..< n_dags { if nll[d] < min_n { min_n = nll[d] } }
					ws: [8]i64
					for d in 0 ..< n_dags { ws[d] = i64(frg.frg_pow2_neg_q16(nll[d] - min_n)) }
					best_a := 0; best_sc: i64 = -1
					for ai in 0 ..< 6 {
						sc: i64 = 0
						for d1 in 0 ..< n_dags {
							w1 := ws[d1]
							for d2 in d1 + 1 ..< n_dags {
								sc += ((w1 * ws[d2]) >> 12) * tv[ai][d1][d2]
							}
						}
						if sc > best_sc { best_sc = sc; best_a = ai }
					}
					u := int(frg.frg_rng_u64(&r) & 1)
					_, m, y := eval_dag_world(d_true, u, DAG_ACT_X[best_a], DAG_ACT_M[best_a])
					if np > 0 && frg.frg_rng_pct(&r, np) { m ~= 1 }
					if np > 0 && frg.frg_rng_pct(&r, np) { y ~= 1 }
					oi := (m << 1) | y
					for d in 0 ..< n_dags { nll[d] += jn[d][best_a][oi] }
				}
				bh = 0; for d in 1 ..< n_dags { if nll[d] < nll[bh] { bh = d } }
				if bh == d_true { ok_t += 1 }
			}
			dag_noisy_rej[di][ni] = ok_r
			dag_noisy_tv[di][ni] = ok_t
		}
	}
	ns_hc4 := u64(time.duration_nanoseconds(time.since(t3)))

	sb := strings.builder_make(); defer strings.builder_destroy(&sb)
	strings.write_string(&sb, "{\n")
	strings.write_string(&sb, "  \"schema\": \"forage-omega-v2-receipt-v1\",\n")
	strings.write_string(&sb, "  \"campaign\": \"forage-omega-v2\",\n")
	strings.write_string(&sb, "  \"authority\": \"proposed\",\n")
	strings.write_string(&sb, "  \"scientific_qualification\": \"HOLD\",\n")
	strings.write_string(&sb, "  \"review_kind\": \"ai_only_self_audit\",\n")
	strings.write_string(&sb, "  \"zero_float\": true,\n")
	strings.write_string(&sb, "  \"zero_div_core\": true,\n")
	strings.write_string(&sb, "  \"ocellus_slots_used\": 0,\n")
	fmt.sbprintf(&sb, "  \"hc1_ramp512_dwell\": {{\"frozen\": [%d,%d,%d,%d,%d], \"imm_relock\": [%d,%d,%d,%d,%d], \"dwell_8\": [%d,%d,%d,%d,%d], \"dwell_16\": [%d,%d,%d,%d,%d], \"dwell_32\": [%d,%d,%d,%d,%d]}},\n",
		hc1_alarms_x10[0], hc1_late[0], hc1_err_q8[0], hc1_fp34[0], hc1_det46[0],
		hc1_alarms_x10[1], hc1_late[1], hc1_err_q8[1], hc1_fp34[1], hc1_det46[1],
		hc1_alarms_x10[2], hc1_late[2], hc1_err_q8[2], hc1_fp34[2], hc1_det46[2],
		hc1_alarms_x10[3], hc1_late[3], hc1_err_q8[3], hc1_fp34[3], hc1_det46[3],
		hc1_alarms_x10[4], hc1_late[4], hc1_err_q8[4], hc1_fp34[4], hc1_det46[4])
	fmt.sbprintf(&sb, "  \"hc2_multipin_jam_120\": {{\"stuck_1\": [%d,%d,%d,%d], \"stuck_2\": [%d,%d,%d,%d], \"stuck_4\": [%d,%d,%d,%d], \"qt_1\": [%d,%d,%d], \"qt_2\": [%d,%d,%d], \"qt_3\": [%d,%d,%d]}},\n",
		hc2_res[0][0], hc2_res[0][1], hc2_res[0][2], hc2_res[0][3],
		hc2_res[1][0], hc2_res[1][1], hc2_res[1][2], hc2_res[1][3],
		hc2_res[2][0], hc2_res[2][1], hc2_res[2][2], hc2_res[2][3],
		qt_res[0][0], qt_res[0][1], qt_res[0][2],
		qt_res[1][0], qt_res[1][1], qt_res[1][2],
		qt_res[2][0], qt_res[2][1], qt_res[2][2])
	fmt.sbprintf(&sb, "  \"hc3_shannon_60\": {{\"K16_full\": [%d,%d,%d,%d], \"K16_es\": [%d,%d,%d,%d], \"K16_qx10\": [%d,%d,%d,%d], \"K32_full\": [%d,%d,%d,%d], \"K32_es\": [%d,%d,%d,%d], \"K32_qx10\": [%d,%d,%d,%d], \"K64_full\": [%d,%d,%d,%d], \"K64_es\": [%d,%d,%d,%d], \"K64_qx10\": [%d,%d,%d,%d], \"shannon_bounds\": [[%d,%d,%d,%d],[%d,%d,%d,%d],[%d,%d,%d,%d]]}},\n",
		hc3_full[0][0], hc3_full[0][1], hc3_full[0][2], hc3_full[0][3],
		hc3_es[0][0], hc3_es[0][1], hc3_es[0][2], hc3_es[0][3],
		hc3_qx10[0][0], hc3_qx10[0][1], hc3_qx10[0][2], hc3_qx10[0][3],
		hc3_full[1][0], hc3_full[1][1], hc3_full[1][2], hc3_full[1][3],
		hc3_es[1][0], hc3_es[1][1], hc3_es[1][2], hc3_es[1][3],
		hc3_qx10[1][0], hc3_qx10[1][1], hc3_qx10[1][2], hc3_qx10[1][3],
		hc3_full[2][0], hc3_full[2][1], hc3_full[2][2], hc3_full[2][3],
		hc3_es[2][0], hc3_es[2][1], hc3_es[2][2], hc3_es[2][3],
		hc3_qx10[2][0], hc3_qx10[2][1], hc3_qx10[2][2], hc3_qx10[2][3],
		shannon_tbl[0][0], shannon_tbl[0][1], shannon_tbl[0][2], shannon_tbl[0][3],
		shannon_tbl[1][0], shannon_tbl[1][1], shannon_tbl[1][2], shannon_tbl[1][3],
		shannon_tbl[2][0], shannon_tbl[2][1], shannon_tbl[2][2], shannon_tbl[2][3])
	fmt.sbprintf(&sb, "  \"hc4_coupled_dag\": {{\"obs_identical_all_8\": %v, \"exact_4dag_actions\": %d, \"exact_8dag_actions\": %d, \"noisy_4dag_marginal_rej_80\": [%d,%d,%d,%d], \"noisy_4dag_tv_win_80\": [%d,%d,%d,%d], \"noisy_8dag_marginal_rej_80\": [%d,%d,%d,%d], \"noisy_8dag_tv_win_80\": [%d,%d,%d,%d]}}\n",
		obs_all_eq, exact4_depth, exact8_depth,
		dag_noisy_rej[0][0], dag_noisy_rej[0][1], dag_noisy_rej[0][2], dag_noisy_rej[0][3],
		dag_noisy_tv[0][0], dag_noisy_tv[0][1], dag_noisy_tv[0][2], dag_noisy_tv[0][3],
		dag_noisy_rej[1][0], dag_noisy_rej[1][1], dag_noisy_rej[1][2], dag_noisy_rej[1][3],
		dag_noisy_tv[1][0], dag_noisy_tv[1][1], dag_noisy_tv[1][2], dag_noisy_tv[1][3])
	strings.write_string(&sb, "}\n")
	_ = os.write_entire_file(fmt.tprintf("%s\\FRG-V2-RECEIPT.json", out_dir), transmute([]u8)strings.to_string(sb))

	bsb := strings.builder_make(); defer strings.builder_destroy(&bsb)
	fmt.sbprintf(&bsb, "suite,elapsed_ns\nhc1_ramp512_dwell,%d\nhc2_multipin_jam,%d\nhc3_shannon_scale,%d\nhc4_coupled_dag,%d\n", ns_hc1, ns_hc2, ns_hc3, ns_hc4)
	_ = os.write_entire_file(fmt.tprintf("%s\\FRG-V2-BENCH.csv", out_dir), transmute([]u8)strings.to_string(bsb))
	fmt.printf("FRG_V2_DONE d16_fp34=%d/30 jam4=%d/%d/%d/%d dag_exact=%d/%d dag4_tv=%d/%d/%d/%d dag8_tv=%d/%d/%d/%d\n",
		hc1_fp34[3], hc2_res[2][0], hc2_res[2][1], hc2_res[2][2], hc2_res[2][3],
		exact4_depth, exact8_depth,
		dag_noisy_tv[0][0], dag_noisy_tv[0][1], dag_noisy_tv[0][2], dag_noisy_tv[0][3],
		dag_noisy_tv[1][0], dag_noisy_tv[1][1], dag_noisy_tv[1][2], dag_noisy_tv[1][3])
}
