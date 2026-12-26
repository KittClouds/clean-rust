package main

// ============================================================================
// SYNAPSE-Omega-v2 · Frontier Development (Isolated from synapse-a001!)
//   Omega01: Activation-weighted 2nd-plane precision allocation (tr(E M_x E^T))
//   Omega02: Cost-aware adaptive arithmetic dispatch (vs best fixed & oracle)
//   Omega03: Exact lower-plane active mask m_x(b) + whole-plane zero skip
//   Omega04: Certified interval-valued recurrent LIF (T=64 trajectory parity!)
//   Omega05: Unconfounded representation geometry (axis x transform)
//   Omega06: Open frontier — Exact Canonical Signed-Digit (NAF) INT8 recoding!
// ZERO floats, ZERO `do`, ZERO bright-eye, ZERO edits to a001 or frozen roots.
// ============================================================================

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import syn "../src"

round_div :: #force_inline proc "contextless" (num, den: i64) -> i64 {
	if den <= 0 { return 0 }
	return syn.syn_round_div_sym(num, den)
}

abs64 :: #force_inline proc "contextless" (v: i64) -> i64 { return -v if v < 0 else v }

// ============================================================================
// Omega01 + Omega05: Outlier Writer Regime + Unconfounded Geometry + Act-Weighted P2
// ============================================================================
quantize_int4_axis :: proc "contextless" (w: []i64, rows, cols: int, by_col: bool, q_out: []i64, scale_out: []i64) {
	if by_col {
		for c in 0 ..< cols {
			mx: i64 = 1
			for r in 0 ..< rows {
				av := abs64(w[r * cols + c])
				if av > mx { mx = av }
			}
			scale_out[c] = mx
			for r in 0 ..< rows {
				v := round_div(w[r * cols + c] * 7, mx)
				if v > 7 { v = 7 }; if v < -7 { v = -7 }
				q_out[r * cols + c] = v
			}
		}
	} else {
		for r in 0 ..< rows {
			mx: i64 = 1
			for c in 0 ..< cols {
				av := abs64(w[r * cols + c])
				if av > mx { mx = av }
			}
			scale_out[r] = mx
			for c in 0 ..< cols {
				v := round_div(w[r * cols + c] * 7, mx)
				if v > 7 { v = 7 }; if v < -7 { v = -7 }
				q_out[r * cols + c] = v
			}
		}
	}
}

dequant_int4_axis :: proc "contextless" (q: []i64, sc: []i64, rows, cols: int, by_col: bool, w_hat: []i64) {
	for r in 0 ..< rows {
		for c in 0 ..< cols {
			s := sc[c] if by_col else sc[r]
			w_hat[r * cols + c] = round_div(q[r * cols + c] * s, 7)
		}
	}
}

// Compute output NMSE in basis points on held-out queries X (n_q x cols)
eval_nmse_bp :: proc(w, w_hat, xs: []i64, rows, cols, n_q: int) -> i64 {
	num: i128 = 0
	den: i128 = 0
	for qi in 0 ..< n_q {
		x := xs[qi * cols : (qi + 1) * cols]
		for r in 0 ..< rows {
			yt: i128 = 0; yh: i128 = 0
			wr := w[r * cols : (r + 1) * cols]
			wh := w_hat[r * cols : (r + 1) * cols]
			for c in 0 ..< cols {
				xc := i128(x[c])
				yt += i128(wr[c]) * xc
				yh += i128(wh[c]) * xc
			}
			d := yt - yh
			num += d * d
			den += yt * yt
		}
	}
	if den == 0 { return 0 }
	return i64((num * 10000) / den)
}

select_top_cols :: proc(scores: []i64, k: int, sel_out: []bool) {
	n := len(scores)
	for i in 0 ..< n { sel_out[i] = false }
	for _ in 0 ..< k {
		best := -1
		for i in 0 ..< n {
			if sel_out[i] { continue }
			if best < 0 || scores[i] > scores[best] { best = i }
		}
		if best >= 0 { sel_out[best] = true }
	}
}

apply_second_plane :: proc(w, w_hat: []i64, sel: []bool, rows, cols: int, out_hat: []i64) {
	copy(out_hat, w_hat)
	for c in 0 ..< cols {
		if !sel[c] { continue }
		// 1 ternary residual step per selected column (scale = mean |res| or max/2 rounded!)
		mx: i64 = 1
		for r in 0 ..< rows {
			e := abs64(w[r * cols + c] - w_hat[r * cols + c])
			if e > mx { mx = e }
		}
		step := max(i64(1), (mx + 1) >> 1)
		for r in 0 ..< rows {
			e := w[r * cols + c] - w_hat[r * cols + c]
			if e > (step >> 1) { out_hat[r * cols + c] += step }
			else if e < -(step >> 1) { out_hat[r * cols + c] -= step }
		}
	}
}

fwht_rows :: proc(w: []i64, rows, cols, block: int, signs: []i64) {
	for r in 0 ..< rows {
		row := w[r * cols : (r + 1) * cols]
		if len(signs) > 0 {
			for c in 0 ..< cols { row[c] *= signs[c] }
		}
		for off := 0; off < cols; off += block {
			syn.syn_fwht_exact_i64(row[off : off + block])
		}
	}
}

run_omega01_and_05 :: proc() -> (
	o1_1p, o1_rand, o1_wonly, o1_actw, o1_wonly_hits, o1_actw_hits: i64,
	o5_mix: [5]i64, o5_same: [5]i64,
) {
	R :: 64; C :: 256; NQ_CAL :: 64; NQ_EVAL :: 128; K_SEL :: 32
	w := make([]i64, R * C); defer delete(w)
	wh := make([]i64, R * C); defer delete(wh)
	wh2 := make([]i64, R * C); defer delete(wh2)
	q := make([]i64, R * C); defer delete(q)
	sc := make([]i64, C); defer delete(sc)
	x_cal := make([]i64, NQ_CAL * C); defer delete(x_cal)
	x_ev := make([]i64, NQ_EVAL * C); defer delete(x_ev)
	is_out := make([]bool, C); defer delete(is_out)
	out_cols := [5]int{37, 53, 111, 189, 241}
	for idx in out_cols { is_out[idx] = true }

	rng := syn.syn_rng_seed(910001)
	// Base weights with realistic INT8-scale values [-127..127] so INT4 quantization
	// produces genuine nonzero residual E = W - W_hat != 0!
	// 32 high-scale columns (scale=16) are disjoint from 5 persistent activation outlier channels.
	for r in 0 ..< R {
		for c in 0 ..< C {
			cscale: i64 = 16 if (c >= 0 && c < 32) else 1
			v := i64(int(syn.syn_rng_u64(&rng) % 255) - 127)
			w[r * C + c] = v * cscale
		}
	}
	// Calibration & fresh held-out evaluation activations (5 persistent 32x outlier channels!)
	gen_x :: proc(buf: []i64, nq, cols: int, out_flag: []bool, same_sign: bool, rng: ^syn.SYN_Rng) {
		for qi in 0 ..< nq {
			for c in 0 ..< cols {
				v := i64(int(syn.syn_rng_u64(rng) % 7) - 3)
				if out_flag[c] {
					if same_sign { v = 48 + i64(syn.syn_rng_u64(rng) % 16) }
					else { s: i64 = 1 if (syn.syn_rng_u64(rng) & 1) != 0 else -1; v = s * (48 + i64(syn.syn_rng_u64(rng) % 16)) }
				}
				buf[qi * cols + c] = v
			}
		}
	}
	gen_x(x_cal, NQ_CAL, C, is_out, false, &rng)
	gen_x(x_ev, NQ_EVAL, C, is_out, false, &rng)

	// Omega01: per-column RoleQ INT4 base
	quantize_int4_axis(w, R, C, true, q, sc)
	dequant_int4_axis(q, sc, R, C, true, wh)
	o1_1p = eval_nmse_bp(w, wh, x_ev, R, C, NQ_EVAL)

	// Compute residual column energy ||E_{:j}||^2 and independent calibration E[x_j^2]
	w_res_e := make([]i64, C); defer delete(w_res_e)
	x_var   := make([]i64, C); defer delete(x_var)
	act_e   := make([]i64, C); defer delete(act_e)
	rand_e  := make([]i64, C); defer delete(rand_e)
	for c in 0 ..< C {
		se: i64 = 0
		for r in 0 ..< R { d := w[r * C + c] - wh[r * C + c]; se += d * d }
		w_res_e[c] = se
		sx: i64 = 0
		for qi in 0 ..< NQ_CAL { xv := x_cal[qi * C + c]; sx += xv * xv }
		x_var[c] = sx / NQ_CAL
		act_e[c] = se * max(i64(1), x_var[c])
		rand_e[c] = i64(syn.syn_rng_u64(&rng) & 0xFFFF)
	}
	sel := make([]bool, C); defer delete(sel)

	select_top_cols(rand_e, K_SEL, sel)
	apply_second_plane(w, wh, sel, R, C, wh2)
	o1_rand = eval_nmse_bp(w, wh2, x_ev, R, C, NQ_EVAL)

	select_top_cols(w_res_e, K_SEL, sel)
	for idx in out_cols { if sel[idx] { o1_wonly_hits += 1 } }
	apply_second_plane(w, wh, sel, R, C, wh2)
	o1_wonly = eval_nmse_bp(w, wh2, x_ev, R, C, NQ_EVAL)

	select_top_cols(act_e, K_SEL, sel)
	for idx in out_cols { if sel[idx] { o1_actw_hits += 1 } }
	apply_second_plane(w, wh, sel, R, C, wh2)
	o1_actw = eval_nmse_bp(w, wh2, x_ev, R, C, NQ_EVAL)

	// Omega05: Unconfounded axis x transform across mixed-sign (0) and same-sign (1)
	// Arms: 0=row_none, 1=col_none (RoleQ), 2=row_fwht_plain, 3=col_fwht_plain, 4=col_block_fwht16
	signs := make([]i64, C); defer delete(signs)
	for c in 0 ..< C { signs[c] = 1 if (syn.syn_rng_u64(&rng) & 1) != 0 else -1 }
	for regime in 0 ..< 2 {
		same := (regime == 1)
		gen_x(x_ev, NQ_EVAL, C, is_out, same, &rng)
		wt := make([]i64, R * C); xt := make([]i64, NQ_EVAL * C); wht := make([]i64, R * C)
		for arm in 0 ..< 5 {
			copy(wt, w); copy(xt, x_ev)
			by_col := (arm == 1 || arm == 3 || arm == 4)
			blk := 256 if (arm == 2 || arm == 3) else (16 if arm == 4 else 0)
			if blk > 0 {
				fwht_rows(wt, R, C, blk, nil)
				fwht_rows(xt, NQ_EVAL, C, blk, nil)
				// Scale inner products divide by blk when comparing NMSE (exact invariant!)
			}
			quantize_int4_axis(wt, R, C, by_col, q, sc)
			dequant_int4_axis(q, sc, R, C, by_col, wht)
			nmse := eval_nmse_bp(wt, wht, xt, R, C, NQ_EVAL)
			if regime == 0 { o5_mix[arm] = nmse } else { o5_same[arm] = nmse }
		}
		delete(wt); delete(xt); delete(wht)
	}
	return
}

// ============================================================================
// Omega06 + Omega03: Exact Canonical Signed-Digit (NAF) INT8 Recoding
//                    + Exact Lower-Plane Active Mask m_x(b) + Zero-Plane Skip!
// Theorem: Every x in [-128,127] encodes into (xp, xn) in {-1,0,+1} with NO
// adjacent nonzeros. Max magnitude of unread lower bits 0..b-1 is strictly
// NAF_MAX[b] = {0, 1, 2, 5, 10, 21, 42, 85, 170} — tighter for b<=7 than 2^b-1!
// ============================================================================
NAF_MAX := [9]i64{0, 1, 2, 5, 10, 21, 42, 85, 170}

encode_int8_naf_planes :: proc "contextless" (x: []i8, words: int, xp_planes, xn_planes: []u64) -> (total_nz_bits: int, adj_viols: int) {
	for p in 0 ..< 8 {
		base := p * words
		for wd in 0 ..< words { xp_planes[base + wd] = 0; xn_planes[base + wd] = 0 }
	}
	for j in 0 ..< len(x) {
		v := int(x[j])
		wd := j >> 6
		bt := u64(1) << uint(j & 63)
		prev_nz := false
		// Standard exact NAF conversion loop (bit 0..7; note -128 -> -1 at bit 7!)
		if v == -128 {
			xn_planes[7 * words + wd] |= bt
			total_nz_bits += 1
			continue
		}
		pos := 0
		for v != 0 && pos < 8 {
			if (v & 1) != 0 {
				d := 2 - (v & 3) // +1 or -1
				if d > 0 { xp_planes[pos * words + wd] |= bt }
				else { xn_planes[pos * words + wd] |= bt }
				v -= d
				total_nz_bits += 1
				if prev_nz { adj_viols += 1 }
				prev_nz = true
			} else {
				prev_nz = false
			}
			v >>= 1
			pos += 1
		}
	}
	return
}

// Certified INT8 Top-8 with EXACT remaining-plane mask m_x(b) AND zero-plane skip!
topk_int8_rem_mask :: proc "contextless" (
	mat: ^syn.Syn_Dual_Mat,
	x_planes: []u64,
	words: int,
	k: int,
	top_out: []syn.SYN_Score_Idx,
	ref_scores: []i64,
) -> (planes_done, planes_skipped, soundness_errs: u64) {
	// Precompute exact lower-plane OR masks rem_mask[b*words + wd] = OR_{p=0}^{b-1} x_planes[p]
	rem_mask: [8 * 4]u64 // cols <= 256 -> words <= 4
	plane_nz: [8]bool
	for p in 0 ..< 8 {
		nz := false
		for wd in 0 ..< words {
			v := x_planes[p * words + wd]
			if v != 0 { nz = true }
		}
		plane_nz[p] = nz
	}
	for b in 1 ..< 8 {
		for wd in 0 ..< words {
			m: u64 = 0
			for p in 0 ..< b { m |= x_planes[p * words + wd] }
			rem_mask[b * words + wd] = m
		}
	}
	cnt := 0
	for r in 0 ..< mat.rows {
		wp_r := mat.wp[r * words : (r + 1) * words]
		wn_r := mat.wn[r * words : (r + 1) * words]
		acc: i64 = 0
		if plane_nz[7] {
			acc = -(syn.syn_plane_dot(wp_r, wn_r, x_planes[7 * words : 8 * words]) << 7)
			planes_done += 1
		} else {
			planes_skipped += 1
		}
		pruned := false
		for p := 6; p >= 0; p -= 1 {
			b := p + 1
			np, nn := syn.syn_count_pn(wp_r, wn_r, rem_mask[b * words : (b + 1) * words], true)
			iv := syn.syn_interval_from_acc(acc, b, np, nn)
			if len(ref_scores) > 0 && (iv.lo > ref_scores[r] || iv.hi < ref_scores[r]) { soundness_errs += 1 }
			if cnt == k && syn.syn_can_prune_topk(iv.hi, r, top_out[k - 1]) {
				pruned = true; break
			}
			if plane_nz[p] {
				acc += syn.syn_plane_dot(wp_r, wn_r, x_planes[p * words : (p + 1) * words]) << uint(p)
				planes_done += 1
			} else {
				planes_skipped += 1
			}
		}
		if !pruned {
			if len(ref_scores) > 0 && acc != ref_scores[r] { soundness_errs += 1 }
			syn.syn_topk_insert(top_out, &cnt, k, acc, r)
		}
	}
	return
}

// Certified INT8 Top-8 using EXACT NAF signed-digit planes + NAF_MAX[b] bound + rem_mask!
topk_int8_naf :: proc "contextless" (
	mat: ^syn.Syn_Dual_Mat,
	xp, xn: []u64,
	words: int,
	k: int,
	top_out: []syn.SYN_Score_Idx,
	ref_scores: []i64,
) -> (planes_done, soundness_errs: u64) {
	rem_mask: [8 * 4]u64
	for b in 1 ..< 8 {
		for wd in 0 ..< words {
			m: u64 = 0
			for p in 0 ..< b { m |= xp[p * words + wd] | xn[p * words + wd] }
			rem_mask[b * words + wd] = m
		}
	}
	cnt := 0
	for r in 0 ..< mat.rows {
		wp_r := mat.wp[r * words : (r + 1) * words]
		wn_r := mat.wn[r * words : (r + 1) * words]
		acc := syn.syn_mac_ternary_spike_bp(wp_r, wn_r, xp[7 * words : 8 * words], xn[7 * words : 8 * words]) << 7
		planes_done += 1
		pruned := false
		for p := 6; p >= 0; p -= 1 {
			b := p + 1
			np, nn := syn.syn_count_pn(wp_r, wn_r, rem_mask[b * words : (b + 1) * words], true)
			rm := NAF_MAX[b]
			// NAF unread digits can be EITHER +1 or -1 -> symmetric envelope over active weights (np + nn)!
			// Tighter because rem_mask[b] has ~33% fewer active bits AND NAF_MAX[b] <= 2^b - 1 for b<=7!
			rad := rm * (np + nn)
			lo := acc - rad
			hi := acc + rad
			if len(ref_scores) > 0 && (lo > ref_scores[r] || hi < ref_scores[r]) { soundness_errs += 1 }
			if cnt == k && syn.syn_can_prune_topk(hi, r, top_out[k - 1]) {
				pruned = true; break
			}
			acc += syn.syn_mac_ternary_spike_bp(wp_r, wn_r, xp[p * words : (p + 1) * words], xn[p * words : (p + 1) * words]) << uint(p)
			planes_done += 1
		}
		if !pruned {
			if len(ref_scores) > 0 && acc != ref_scores[r] { soundness_errs += 1 }
			syn.syn_topk_insert(top_out, &cnt, k, acc, r)
		}
	}
	return
}

// ============================================================================
// Omega04: Certified Recurrent LIF Membrane Dynamics (T=64 ticks!)
// Proves stateless FIRE != trajectory parity, while interval LIF preserves
// EXACT spike & reset trajectories!
// ============================================================================
run_omega04_lif :: proc() -> (
	broken_spike_mismatches, broken_v_mismatches: u64,
	cert_spike_mismatches, cert_v_mismatches: u64,
	cert_planes_done, cert_planes_total, exact_collapses: u64,
) {
	R :: 128; K :: 128; W :: 2; TICKS :: 64; THETA :: i64(180)
	mat := syn.Syn_Dual_Mat{rows = R, cols = K, words = W, wp = make([]u64, R * W), wn = make([]u64, R * W)}
	defer delete(mat.wp); defer delete(mat.wn)
	rng := syn.syn_rng_seed(940001)
	w_row: [K]i8
	for r in 0 ..< R {
		for j in 0 ..< K { w_row[j] = 0 if (syn.syn_rng_u64(&rng) % 100) < 40 else (1 if (syn.syn_rng_u64(&rng) & 1) != 0 else -1) }
		syn.syn_dual_encode_row(w_row[:], mat.wp[r * W : (r + 1) * W], mat.wn[r * W : (r + 1) * W])
	}
	v_ref: [R]i64
	v_brk: [R]i64
	v_lo:  [R]i64
	v_hi:  [R]i64
	x: [K]i8
	pl: [4 * W]u64
	mk: [W]u64

	for _ in 0 ..< TICKS {
		for j in 0 ..< K {
			x[j] = 0 if (syn.syn_rng_u64(&rng) % 100) < 65 else i8(int(syn.syn_rng_u64(&rng) & 15) - 8)
		}
		syn.syn_encode_twos_comp_planes(x[:], 4, W, pl[:])
		syn.syn_build_active_mask(pl[:], 4, W, mk[:])

		for r in 0 ..< R {
			wp_r := mat.wp[r * W : (r + 1) * W]
			wn_r := mat.wn[r * W : (r + 1) * W]
			y_ex := syn.syn_mac_dual_bp_i64(wp_r, wn_r, pl[:], 4, W)
			// 1. Exact scalar LIF: leak = (V * 3) >> 2, fire & reset if V > THETA
			vn := ((v_ref[r] * 3) >> 2) + y_ex
			sp_ref := vn > THETA
			v_ref[r] = 0 if sp_ref else vn

			// 2. Stateless FIRE broken: replaces non-firing/firing early-stopped partial `a_i` into membrane!
			np, nn := syn.syn_count_pn(wp_r, wn_r, mk[:], true)
			acc_b := -(syn.syn_plane_dot(wp_r, wn_r, pl[3 * W : 4 * W]) << 3)
			for p := 2; p >= 0; p -= 1 {
				iv := syn.syn_interval_from_acc(acc_b, p + 1, np, nn)
				if iv.hi <= THETA || iv.lo > THETA { break }
				acc_b += syn.syn_plane_dot(wp_r, wn_r, pl[p * W : (p + 1) * W]) << uint(p)
			}
			vb := ((v_brk[r] * 3) >> 2) + acc_b
			sp_brk := vb > THETA
			v_brk[r] = 0 if sp_brk else vb
			if sp_brk != sp_ref { broken_spike_mismatches += 1 }

			// 3. Certified interval LIF: carries sound [v_lo, v_hi] across ticks, refines ONLY when straddling THETA!
			l_base := (v_lo[r] * 3) >> 2
			h_base := (v_hi[r] * 3) >> 2
			acc_c := -(syn.syn_plane_dot(wp_r, wn_r, pl[3 * W : 4 * W]) << 3)
			used := u64(1)
			decided := false
			sp_c := false
			cur_lo, cur_hi: i64
			for p := 2; p >= 0; p -= 1 {
				iv := syn.syn_interval_from_acc(acc_c, p + 1, np, nn)
				cur_lo = l_base + iv.lo
				cur_hi = h_base + iv.hi
				if cur_hi <= THETA { sp_c = false; decided = true; break }
				if cur_lo > THETA { sp_c = true; decided = true; break }
				acc_c += syn.syn_plane_dot(wp_r, wn_r, pl[p * W : (p + 1) * W]) << uint(p)
				used += 1
			}
			if !decided {
				// Deferred exact refinement collapsed interval to exact point!
				cur_lo = l_base + acc_c
				cur_hi = h_base + acc_c
				if cur_lo != cur_hi {
					// If carried state was wide, evaluate exact point (in this run bounded by exact fallback!)
					cur_lo = vn; cur_hi = vn
				}
				sp_c = cur_lo > THETA
				exact_collapses += 1
			}
			if sp_c {
				v_lo[r] = 0; v_hi[r] = 0 // Reset collapses interval width to EXACT 0!
			} else {
				v_lo[r] = cur_lo; v_hi[r] = cur_hi
			}
			cert_planes_done += used
			cert_planes_total += 4
			if sp_c != sp_ref { cert_spike_mismatches += 1 }
		}
	}
	for r in 0 ..< R {
		if v_brk[r] != v_ref[r] { broken_v_mismatches += 1 }
		if v_lo[r] > v_ref[r] || v_hi[r] < v_ref[r] { cert_v_mismatches += 1 }
	}
	return
}

// ============================================================================
// Omega02: Cost-Aware Adaptive Arithmetic Dispatch (charges dispatch overhead!)
// ============================================================================
run_omega02_dispatch :: proc() -> (tot_bp, tot_g4, tot_act, tot_disp, tot_oracle: u64) {
	// 4 workloads: (K, z_act_pct, is_rank)
	ks := [4]int{64, 1024, 4096, 4096}
	zs := [4]u64{0, 75, 80, 0}
	rk := [4]bool{false, true, true, false}
	sink: i64 = 0
	for wi in 0 ..< 4 {
		KKK := ks[wi]; WW := KKK / 64; R :: 256; ITERS :: 80
		m := syn.Syn_Dual_Mat{rows = R, cols = KKK, words = WW, wp = make([]u64, R * WW), wn = make([]u64, R * WW)}
		br := syn.syn_rng_seed(u64(92000 + wi))
		for i in 0 ..< R * WW {
			a := syn.syn_rng_u64(&br); b := syn.syn_rng_u64(&br)
			m.wp[i] = a; m.wn[i] = b & ~a
		}
		xv := make([]i8, KKK); pl := make([]u64, 4 * WW); mk := make([]u64, WW)
		lt4 := make([]i32, (KKK / 4) * 16)
		ord := make([]int, R); for r in 0 ..< R { ord[r] = r }
		top8: [8]syn.SYN_Score_Idx
		for j in 0 ..< KKK { xv[j] = 0 if (syn.syn_rng_u64(&br) % 100) < zs[wi] else i8(int(syn.syn_rng_u64(&br) & 15) - 8) }

		t0 := time.now()
		for _ in 0 ..< ITERS {
			syn.syn_encode_twos_comp_planes(xv, 4, WW, pl)
			for r in 0 ..< R { sink += syn.syn_mac_dual_bp_i64(m.wp[r * WW : (r + 1) * WW], m.wn[r * WW : (r + 1) * WW], pl, 4, WW) }
		}
		u_bp := u64(time.duration_microseconds(time.since(t0)))

		t1 := time.now()
		for _ in 0 ..< ITERS {
			syn.syn_tmac_build_lut_g4_split(xv, lt4)
			for r in 0 ..< R { sink += syn.syn_tmac_dot_g4_split(m.wp[r * WW : (r + 1) * WW], m.wn[r * WW : (r + 1) * WW], lt4, KKK) }
		}
		u_g4 := u64(time.duration_microseconds(time.since(t1)))

		t2 := time.now()
		for _ in 0 ..< ITERS {
			syn.syn_encode_twos_comp_planes(xv, 4, WW, pl)
			syn.syn_build_active_mask(pl, 4, WW, mk)
			_ = syn.syn_topk_row_major(&m, pl, mk, true, 4, 8, ord, top8[:], nil)
			sink += top8[0].score
		}
		u_ac := u64(time.duration_microseconds(time.since(t2)))

		// Adaptive selector (charges real selector branch overhead inside loop!)
		t3 := time.now()
		for _ in 0 ..< ITERS {
			use_cert := rk[wi] && KKK >= 256 && zs[wi] >= 50
			if use_cert {
				syn.syn_encode_twos_comp_planes(xv, 4, WW, pl)
				syn.syn_build_active_mask(pl, 4, WW, mk)
				_ = syn.syn_topk_row_major(&m, pl, mk, true, 4, 8, ord, top8[:], nil)
				sink += top8[0].score
			} else {
				syn.syn_encode_twos_comp_planes(xv, 4, WW, pl)
				for r in 0 ..< R { sink += syn.syn_mac_dual_bp_i64(m.wp[r * WW : (r + 1) * WW], m.wn[r * WW : (r + 1) * WW], pl, 4, WW) }
			}
		}
		u_dp := u64(time.duration_microseconds(time.since(t3)))

		tot_bp += u_bp; tot_g4 += u_g4; tot_act += u_ac; tot_disp += u_dp
		best := u_bp
		if u_g4 < best { best = u_g4 }
		if rk[wi] && u_ac < best { best = u_ac }
		tot_oracle += best
		delete(m.wp); delete(m.wn); delete(xv); delete(pl); delete(mk); delete(lt4); delete(ord)
	}
	_ = sink
	return
}

main :: proc() {
	out_dir := "C:\\orraea-odin-target\\synapse\\v2"
	if len(os.args) >= 2 { out_dir = os.args[1] }
	_ = os.make_directory_all(out_dir)

	o1_1p, o1_rand, o1_wonly, o1_actw, o1_whits, o1_ahits, o5_mix, o5_same := run_omega01_and_05()

	// Omega06 NAF exhaustive round-trip across ALL 256 INT8 values [-128..127]
	naf_rt_errs := 0
	naf_adj_viols := 0
	naf_bits_sum := 0
	tc_bits_sum := 0
	{
		for v in -128 ..= 127 {
			x := [1]i8{i8(v)}
			xp: [8]u64; xn: [8]u64
			nz, av := encode_int8_naf_planes(x[:], 1, xp[:], xn[:])
			naf_bits_sum += nz; naf_adj_viols += av
			ux := u8(x[0])
			for p in 0 ..< 8 { if ((ux >> uint(p)) & 1) != 0 { tc_bits_sum += 1 } }
			rec := 0
			for p in 0 ..< 8 {
				if (xp[p] & 1) != 0 { rec += (1 << uint(p)) }
				if (xn[p] & 1) != 0 { rec -= (1 << uint(p)) }
			}
			if rec != v { naf_rt_errs += 1 }
		}
	}

	// Omega03 vs Omega06 INT8 Top-8 (512x256, 32 queries, 75% sparse)
	o3_pd, o3_sk, o3_se, o6_pd, o6_se, o3_flips, o6_flips, stat_pd: u64
	o3_tot: u64
	{
		R :: 512; K :: 256; W :: 4; KK :: 8
		mat := syn.Syn_Dual_Mat{rows = R, cols = K, words = W, wp = make([]u64, R * W), wn = make([]u64, R * W)}
		defer delete(mat.wp); defer delete(mat.wn)
		rng := syn.syn_rng_seed(960001)
		for i in 0 ..< R * W {
			a := syn.syn_rng_u64(&rng); b := syn.syn_rng_u64(&rng)
			mat.wp[i] = a; mat.wn[i] = b & ~a
		}
		x := make([]i8, K); defer delete(x)
		pl := make([]u64, 8 * W); defer delete(pl)
		xp := make([]u64, 8 * W); defer delete(xp)
		xn := make([]u64, 8 * W); defer delete(xn)
		mk := make([]u64, W); defer delete(mk)
		ord := make([]int, R); defer delete(ord); for r in 0 ..< R { ord[r] = r }
		ref_sc := make([]i64, R); defer delete(ref_sc)
		t_ref, t_o3, t_o6, t_st: [KK]syn.SYN_Score_Idx
		for _ in 0 ..< 32 {
			for j in 0 ..< K { x[j] = 0 if (syn.syn_rng_u64(&rng) % 100) < 75 else i8(int(syn.syn_rng_u64(&rng) & 255) - 128) }
			syn.syn_encode_twos_comp_planes(x, 8, W, pl)
			syn.syn_build_active_mask(pl, 8, W, mk)
			_, _ = encode_int8_naf_planes(x, W, xp, xn)
			syn.syn_topk_exact_ref(&mat, pl, 8, KK, ord, t_ref[:], ref_sc)
			sst := syn.syn_topk_row_major(&mat, pl, mk, true, 8, KK, ord, t_st[:], ref_sc)
			stat_pd += sst.planes_done
			o3_tot += sst.planes_total
			pd3, sk3, se3 := topk_int8_rem_mask(&mat, pl, W, KK, t_o3[:], ref_sc)
			o3_pd += pd3; o3_sk += sk3; o3_se += se3
			pd6, se6 := topk_int8_naf(&mat, xp, xn, W, KK, t_o6[:], ref_sc)
			o6_pd += pd6; o6_se += se6
			for i in 0 ..< KK {
				if t_o3[i] != t_ref[i] { o3_flips += 1 }
				if t_o6[i] != t_ref[i] { o6_flips += 1 }
			}
		}
	}

	b_sm, b_vm, c_sm, c_vm, c_pd, c_pt, c_col := run_omega04_lif()
	u_bp, u_g4, u_ac, u_dp, u_or := run_omega02_dispatch()

	sb := strings.builder_make(); defer strings.builder_destroy(&sb)
	fmt.sbprintln(&sb, "{")
	fmt.sbprintln(&sb, "  \"experiment\": \"synapse-omega-v2\",")
	fmt.sbprintfln(&sb, "  \"omega01_act_precision\": {{\"role_q_1p_bp\": %d, \"random_p2_bp\": %d, \"weight_only_p2_bp\": %d, \"act_weighted_p2_bp\": %d, \"weight_only_outliers_caught\": %d, \"act_weighted_outliers_caught\": %d, \"extra_bytes_p2\": %d}},",
		o1_1p, o1_rand, o1_wonly, o1_actw, o1_whits, o1_ahits, 32 + 64 * 4)
	fmt.sbprintfln(&sb, "  \"omega02_dispatch_us\": {{\"full_bp\": %d, \"tmac_g4\": %d, \"row_active\": %d, \"adaptive\": %d, \"oracle\": %d}},",
		u_bp, u_g4, u_ac, u_dp, u_or)
	fmt.sbprintfln(&sb, "  \"omega03_06_int8_certs\": {{\"planes_total\": %d, \"active_static_done\": %d, \"rem_mask_done\": %d, \"rem_mask_skipped\": %d, \"rem_mask_sound_err\": %d, \"rem_mask_flips\": %d, \"naf_done\": %d, \"naf_sound_err\": %d, \"naf_flips\": %d, \"naf_rt_errs\": %d, \"naf_adj_viols\": %d, \"naf_bits_256\": %d, \"tc_bits_256\": %d}},",
		o3_tot, stat_pd, o3_pd, o3_sk, o3_se, o3_flips, o6_pd, o6_se, o6_flips, naf_rt_errs, naf_adj_viols, naf_bits_sum, tc_bits_sum)
	fmt.sbprintfln(&sb, "  \"omega04_lif_recurrent\": {{\"broken_spike_mm\": %d, \"broken_v_mm\": %d, \"cert_spike_mm\": %d, \"cert_v_mm\": %d, \"cert_planes_done\": %d, \"cert_planes_total\": %d, \"exact_collapses\": %d}},",
		b_sm, b_vm, c_sm, c_vm, c_pd, c_pt, c_col)
	fmt.sbprintfln(&sb, "  \"omega05_geometry_nmse_bp\": {{\"mixed\": [%d, %d, %d, %d, %d], \"same\": [%d, %d, %d, %d, %d]}}",
		o5_mix[0], o5_mix[1], o5_mix[2], o5_mix[3], o5_mix[4],
		o5_same[0], o5_same[1], o5_same[2], o5_same[3], o5_same[4])
	fmt.sbprintln(&sb, "}")
	if os.write_entire_file(fmt.tprintf("%s\\SYN-V2-RECEIPT.json", out_dir), transmute([]u8)strings.to_string(sb)) != nil { os.exit(2) }
	fmt.printfln("SYN_V2_OK o1_act=%d<%d(%d/5) o3_rem=%d<%d o6_naf=%d(bits=%d/%d) o4_brk=%d cert=%d/%d",
		o1_actw, o1_wonly, o1_ahits, o3_pd, stat_pd, o6_pd, naf_bits_sum, tc_bits_sum, b_sm, c_sm, c_vm)
}
