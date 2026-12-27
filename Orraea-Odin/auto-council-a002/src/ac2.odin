package auto_council_a002

// ============================================================================
// AUTO-COUNCIL-A002 · Auto-Jiggling Council + `synapse_law` Close to `forage_law`
//
// Compares 3 placements/configurations starting from uniform cold K=8 soup:
//   P0_NO_SYNAPSE     : auto-council-a001 baseline (GW, PW, FP, GW->PW, PW->GW)
//   P1_SYN_FAR        : `synapse_law` far from Forage (stuck on static offset 0!)
//   P2_SYN_NEAR_FRG   : `synapse_law` RIGHT NEXT TO `forage_law`:
//                         (a) `syn.moe_route_topk_certified` does early-exit bitplane
//                             Top-K routing directly on Forage's window losses
//                         (b) `syn.pursue_residuals` + `syn.eval_layer_certified_checked`
//                             fits & evaluates holdout-certified dyadic SwiGLU neurons
//                             directly on Forage's hunted 6-bit slice AND joins the
//                             auto-jiggling self-wiring pool (including SYN->PW peel!)
//
// Live-imports unmodified house tiles. Zero floats, zero `do` in `src/*.odin`.
// Authority: proposed · Qualification: HOLD · Review: ai_only_self_audit
// ============================================================================

import pc  "../../perfect-cell-a001/src"
import phx "../../glasswing-phoenix-a001/src"
import pw  "../../phantomwing-a003/src"
import frg "../../forage_law/src"
import crd "../../credit_law/src"
import hm  "../../homeo_law/src"
import syn "../../synapse_law/src"

SEEDS      :: 16
TICKS      :: 2048
EVAL_START :: 256
LATE_START :: 1536
SHAP_WIN   :: 64
N_WIN      :: 3

WIN_OFFSETS := [N_WIN]uint{0, 4, 8}

World_Kind :: enum u8 {
	W0_MAJ5_OFF4    = 0, // Specialist GW world (offset 4)
	W1_3XOR_OFF8    = 1, // Specialist Forage -> PW world (offset 8)
	W2_SPLIT_ASYM   = 2, // Split-Brain: MAJ5(0..4) XOR (b8 & b9)
	W3_BOILING_FROG = 3, // Law A -> Law B (75% overlap at t=768)
	W4_BAND_OFF8    = 4, // Gated dyadic band (2*v0 + v1 >= 5) hidden at offset 8 (Forage + Synapse sweet spot!)
	W5_BAND_XOR_OFF8 = 5, // Split-Brain #2: (2*v0 + v1 >= 5) XOR (b2 & b3) at offset 8 -> SYN -> PW peel!
	W6_NULL_CTRL    = 6, // True independent RNG -> MUST regress all edges to K=2 & admit 0 Synapse neurons!
}

Placement :: enum u8 {
	P0_NO_SYNAPSE   = 0, // No Synapse-Law
	P1_SYN_FAR      = 1, // Synapse-Law isolated from Forage (stuck at offset 0)
	P2_SYN_NEAR_FRG = 2, // Synapse-Law coupled right next to Forage-Law!
}

// Self-wired topology carved by the auto-jiggling council:
Edge_Mode :: enum u8 {
	CLAD_K2       = 0,
	SPEC_GW       = 1,
	SPEC_PW       = 2,
	SPEC_FP       = 3,
	SPEC_SYN      = 4, // Crystallized Forage -> Synapse SwiGLU path!
	PEEL_GW_TO_PW = 5, // Crystallized GW -> PW residual peel
	PEEL_SYN_TO_PW = 6, // Crystallized Forage -> Synapse -> PW residual peel!
}

Row :: struct {
	world:         World_Kind,
	place:         Placement,
	acc_pm:        u32,
	late_pm:       u32,
	edge_counts:   [7]u32,
	mean_k_active: u32,
	syn_fits:      u32, // holdout-certified Synapse banks admitted
	syn_planes_rd: u64, // actual bitplanes read by Synapse certified eval + MoE router
	syn_planes_tot: u64, // total bitplanes without early-exit
}

eval_maj5 :: #force_inline proc "contextless" (s: u32) -> u8 {
	return 1 if pc.pc_popcnt16(u16(s & 0x1F)) >= 3 else 0
}

// Convert a 6-bit slice into Synapse's 4-int vector `Vec`:
//   v0 = bits 0..1 (0..3), v1 = bits 2..3 (0..3), v2 = bits 4..5 (0..3), v3 = popcount(0..5)
slice6_to_vec :: #force_inline proc "contextless" (s6: u8) -> syn.Vec {
	v0 := int(s6 & 3)
	v1 := int((s6 >> 2) & 3)
	v2 := int((s6 >> 4) & 3)
	v3 := int(pc.pc_popcnt16(u16(s6 & 63)))
	return {v0, v1, v2, v3}
}

step_world :: proc "contextless" (w: World_Kind, t: int, rng, null_rng: ^u64) -> (x24: u32, y: u8) {
	x24 = u32(pc.pc_xorshift64(rng) & 0x00FF_FFFF)
	switch w {
	case .W0_MAJ5_OFF4:
		y = eval_maj5(x24 >> 4)
	case .W1_3XOR_OFF8:
		s := (x24 >> 8) & 63
		y = u8(((s >> 0) ~ (s >> 1) ~ (s >> 2)) & 1)
	case .W2_SPLIT_ASYM:
		m5 := eval_maj5(x24)
		q2 := u8(((x24 >> 8) & 1) & ((x24 >> 9) & 1))
		y = m5 ~ q2
	case .W3_BOILING_FROG:
		b0 := u8((x24 >> 0) & 1); b1 := u8((x24 >> 1) & 1)
		b2 := u8((x24 >> 2) & 1); b3 := u8((x24 >> 3) & 1)
		y = (b0 ~ b1) if t < 768 else ((b0 ~ b1) ~ (b2 & b3))
	case .W4_BAND_OFF8:
		// Gated dyadic linear threshold hidden at bus offset 8: 2*v0 + v1 >= 5
		s := u8((x24 >> 8) & 63)
		v0 := int(s & 3); v1 := int((s >> 2) & 3)
		y = 1 if (2*v0 + v1 >= 5) else 0
	case .W5_BAND_XOR_OFF8:
		// Split-Brain #2 at offset 8: (2*v0 + v1 >= 5) XOR (b4 & b5) -> 75/25 split needing SYN -> PW peel!
		s := u8((x24 >> 8) & 63)
		v0 := int(s & 3); v1 := int((s >> 2) & 3)
		band := u8(1) if (2*v0 + v1 >= 5) else 0
		q2 := u8(((s >> 4) & 1) & ((s >> 5) & 1))
		y = band ~ q2
	case .W6_NULL_CTRL:
		y = u8(pc.pc_xorshift64(null_rng) & 1)
	}
	return x24, y
}

PW_Alg :: struct {
	obs_mask: u64,
	obs_y:    u64,
	votes:    [64]i8,
	rm_tt:    u64,
	solved:   bool,
	ticks:    u32,
}

pw_pred :: #force_inline proc "contextless" (n: ^PW_Alg, idx6: u8) -> (bit: u8, active: bool) {
	if !n.solved { return 0, false }
	return u8((n.rm_tt >> uint(idx6 & 63)) & 1), true
}

pw_upd :: proc "contextless" (n: ^PW_Alg, idx6: u8, y: u8, basis: ^[pw.PW4_RM2_MAX_BAS]u64, k_bas: int) {
	k := uint(idx6 & 63)
	bit := u64(1) << k
	n.obs_mask |= bit
	if (y & 1) != 0 {
		if n.votes[k] < 60 { n.votes[k] += 1 }
	} else {
		if n.votes[k] > -60 { n.votes[k] -= 1 }
	}
	if n.votes[k] >= 0 { n.obs_y |= bit } else { n.obs_y &= ~bit }
	n.ticks += 1
	if !n.solved && n.ticks >= 32 && (n.ticks & 15) == 0 {
		res := pw.pw4_solve_rm2(n.obs_y, n.obs_mask, basis[:], k_bas)
		if res.inconsistent == 0 && res.obs_count >= 24 && res.rank >= 18 {
			n.rm_tt = res.tt; n.solved = true; return
		}
		if res.inconsistent > 0 && res.obs_count >= 28 {
			bill: u64 = 0
			tt_n, ok_n := pw.pw4_solve_rm2_noisy1(n.obs_y, n.obs_mask, basis[:], k_bas, &bill)
			if ok_n { n.rm_tt = tt_n; n.solved = true }
		}
	}
}

build_rm2_basis :: proc "contextless" (basis: ^[pw.PW4_RM2_MAX_BAS]u64) -> int {
	pins: [6]u64
	for p in 0 ..< 6 {
		m: u64 = 0
		for row_i in uint(0) ..< 64 {
			if ((row_i >> uint(p)) & 1) != 0 { m |= (u64(1) << row_i) }
		}
		pins[p] = m
	}
	return pw.pw4_build_rm2_basis(pins[:], 6, ~u64(0), basis)
}

relative_shapley_pick :: proc "contextless" (phi: []int, preds: []i32) -> (y: u8, best_org: int) {
	min_p := phi[0]; best_p := phi[0]; best_org = 0
	for j in 1 ..< len(phi) {
		if phi[j] < min_p  { min_p = phi[j] }
		if phi[j] > best_p { best_p = phi[j]; best_org = j }
	}
	if preds[best_org] != 0 && best_p > min_p {
		return (1 if preds[best_org] > 0 else 0), best_org
	}
	sum: i32 = 0
	for j in 0 ..< len(phi) {
		sum += i32(phi[j] - min_p + 1) * preds[j]
	}
	return (1 if sum >= 0 else 0), best_org
}

// Per-window Synapse-Law certified SwiGLU bank (64 even train + 64 odd holdout = 128 samples!)
Syn_Node :: struct {
	xs:      syn.Samples,
	ys:      syn.Targets,
	n_samp:  int,
	bank:    syn.Bank,
	fitted:  bool,
	ok:      bool,
}

Syn_Dict :: struct {
	ps:      [5]syn.Dyadic2_BP,
	vals:    [2]syn.Dyadic2_BP,
	moe_row: [N_WIN]syn.Dyadic2_BP,
}

build_syn_dict :: proc() -> (d: Syn_Dict) {
	// Standard Synapse-Law dyadic projection dictionary over 4-int Vec {v0, v1, v2, v3}
	p0 := [4]int{2, 1, 0, 0}; d.ps[0], _ = syn.encode_dyadic2_checked(p0[:])
	p1 := [4]int{1, -1, 0, 0}; d.ps[1], _ = syn.encode_dyadic2_checked(p1[:])
	p2 := [4]int{1, 1, 0, 0}; d.ps[2], _ = syn.encode_dyadic2_checked(p2[:])
	p3 := [4]int{1, 0, 0, 0}; d.ps[3], _ = syn.encode_dyadic2_checked(p3[:])
	p4 := [4]int{0, 1, 0, 0}; d.ps[4], _ = syn.encode_dyadic2_checked(p4[:])

	v0 := [4]int{0, 0, 0, 0}; d.vals[0], _ = syn.encode_dyadic2_checked(v0[:]) // pure bias/step gate!
	v1 := [4]int{1, 0, 0, 0}; d.vals[1], _ = syn.encode_dyadic2_checked(v1[:])

	// 3 identity MoE router rows scoring Forage's 3 window negative-loss scores!
	r0 := [3]int{1, 0, 0}; d.moe_row[0], _ = syn.encode_dyadic2_checked(r0[:])
	r1 := [3]int{0, 1, 0}; d.moe_row[1], _ = syn.encode_dyadic2_checked(r1[:])
	r2 := [3]int{0, 0, 1}; d.moe_row[2], _ = syn.encode_dyadic2_checked(r2[:])
	return d
}

syn_node_eval :: proc(sn: ^Syn_Node, v: syn.Vec, rd, tot: ^u64) -> (bit: u8, active: bool) {
	if !sn.ok || len(sn.bank) == 0 { return 0, false }
	x_arr := v
	r := syn.eval_layer_certified_checked(sn.bank[:], x_arr[:], 8)
	rd^  += u64(r.ops_u32)
	tot^ += u64(len(sn.bank) * 8)
	y_out := int(i64(r.result_u64))
	return (1 if y_out >= 16 else 0), true
}

syn_node_observe :: proc(sn: ^Syn_Node, v: syn.Vec, y_bit: u8, dict: ^Syn_Dict) -> bool {
	if sn.fitted { return false }
	sn.xs[sn.n_samp] = v
	sn.ys[sn.n_samp] = 32 if y_bit != 0 else 0 // native Synapse gated-step target {0, 32}!
	sn.n_samp += 1
	if sn.n_samp == 128 {
		sn.fitted = true
		r := syn.pursue_residuals(&sn.xs, &sn.ys, dict.ps[:], dict.vals[:], 2, &sn.bank)
		if (r.status_u8 == syn.ST_OK || r.status_u8 == syn.ST_EXACT_FIT) && len(sn.bank) > 0 {
			sn.ok = true
			return true
		}
	}
	return false
}

Auto2_Scratch :: struct {
	gw_main:    phx.PHX_Poly_Escalator_V3,
	pw_win:     [N_WIN]PW_Alg,
	pw_res_gw:  [N_WIN]PW_Alg, // GW -> PW residual peel
	pw_res_syn: [N_WIN]PW_Alg, // SYN -> PW residual peel!
	syn_win:    [N_WIN]Syn_Node,
}

run_cell :: proc(w: World_Kind, place: Placement, sc: ^Auto2_Scratch, dict: ^Syn_Dict) -> Row {
	row := Row{world = w, place = place}
	basis: [pw.PW4_RM2_MAX_BAS]u64
	k_bas := build_rm2_basis(&basis)
	hits, tot, lhits, ltot, k_sum: u64

	use_syn := (place != .P0_NO_SYNAPSE)
	syn_near_frg := (place == .P2_SYN_NEAR_FRG)

	for seed in u64(0) ..< SEEDS {
		w_rng := 0xAC02_0001 ~ (u64(w) * 0x9E37_79B9_7F4A_7C15) ~ ((seed + 1) * 0xD1B5_4A32_D192_ED03)
		n_rng := 0xAC02_BEEF ~ (u64(w) * 0x2545_F491_4F6C_DD1D) ~ ((seed + 1) * 0x94D0_49BB_1331_11EB)
		if w_rng == 0 { w_rng = 1 }; if n_rng == 0 { n_rng = 1 }

		phx.phx_pe3_reset(&sc.gw_main, true, 160, 256)
		for wi in 0 ..< N_WIN {
			sc.pw_win[wi]     = {}
			sc.pw_res_gw[wi]  = {}
			sc.pw_res_syn[wi] = {}
			sc.syn_win[wi]    = {}
		}

		pair_lut: [4]u8; pair_seen: [4]bool
		win_loss: [N_WIN]int
		syn_loss: [N_WIN]int
		rgw_loss: [N_WIN]int
		rsyn_loss: [N_WIN]int

		act_pw_win:  u8 = 0
		act_syn_win: u8 = 0
		act_rgw_win: u8 = 0
		act_rsyn_win: u8 = 0

		k_active: i32 = 8
		mode := Edge_Mode.CLAD_K2

		// 6 candidate pathways: 0=GW, 1=PW, 2=FP, 3=SYN, 4=GW->PW, 5=SYN->PW
		buf_p: [6][SHAP_WIN]i32
		buf_y: [SHAP_WIN]i32
		buf_at := 0
		phi: [6]int = {1, 1, 1, 1, 1, 1}
		cred_r: crd.Receipt
		win_hits: [6]u64
		pw_schm := hm.start(0)

		for t in 0 ..< TICKS {
			x24, y := step_world(w, t, &w_rng, &n_rng)
			y_pm1: i32 = 1 if y != 0 else -1

			p_org: [6]i32
			// 0: Glasswing
			g_bit: u8 = 1 if phx.phx_pe3_predict_pm1(&sc.gw_main, x24) > 0 else 0
			p_org[0] = 1 if g_bit != 0 else -1

			// 1: Phantomwing on Forage-selected window
			idx_pw := u8((x24 >> WIN_OFFSETS[act_pw_win]) & 63)
			pw_b, pw_ok := pw_pred(&sc.pw_win[act_pw_win], idx_pw)
			p_org[1] = (1 if pw_b != 0 else -1) if pw_ok else 0

			// 2: Fast-Pair reflex
			fp_idx := u32(x24 & 3)
			if pair_seen[fp_idx] { p_org[2] = 1 if pair_lut[fp_idx] != 0 else -1 }

			// 3: Synapse-Law certified SwiGLU neuron (at Forage's hunted window if NEAR, else fixed offset 0 if FAR!)
			syn_b: u8 = 0
			syn_ok := false
			if use_syn {
				sw := act_syn_win if syn_near_frg else u8(0)
				s6 := u8((x24 >> WIN_OFFSETS[sw]) & 63)
				syn_b, syn_ok = syn_node_eval(&sc.syn_win[sw], slice6_to_vec(s6), &row.syn_planes_rd, &row.syn_planes_tot)
				if syn_ok { p_org[3] = 1 if syn_b != 0 else -1 }
			}

			// 4: Residual Peel GW -> PW
			idx_rgw := u8((x24 >> WIN_OFFSETS[act_rgw_win]) & 63)
			rgw_b, rgw_ok := pw_pred(&sc.pw_res_gw[act_rgw_win], idx_rgw)
			if rgw_ok {
				comb := g_bit ~ rgw_b
				p_org[4] = 1 if comb != 0 else -1
			}

			// 5: Residual Peel SYN -> PW (only when Synapse is near Forage!)
			if syn_near_frg && syn_ok {
				idx_rsyn := u8((x24 >> WIN_OFFSETS[act_rsyn_win]) & 63)
				rsyn_b, rsyn_ok := pw_pred(&sc.pw_res_syn[act_rsyn_win], idx_rsyn)
				if rsyn_ok {
					comb := syn_b ~ rsyn_b
					p_org[5] = 1 if comb != 0 else -1
				}
			}

			// Decision via carved auto-wired mode (or relative Shapley while cold!)
			final_y: u8 = 0
			if mode == .CLAD_K2 {
				final_y, _ = relative_shapley_pick(phi[:], p_org[:])
			} else {
				idx := int(mode) - 1
				if idx >= 0 && idx < 6 && p_org[idx] != 0 {
					final_y = 1 if p_org[idx] > 0 else 0
				} else {
					final_y, _ = relative_shapley_pick(phi[:], p_org[:])
				}
			}

			if t >= EVAL_START {
				tot += 1
				if final_y == y { hits += 1 }
			}
			if t >= LATE_START {
				ltot += 1
				if final_y == y { lhits += 1 }
			}

			// ---- Post-Tick Causal Updates ----
			_ = phx.phx_pe3_step(&sc.gw_main, x24, int(y_pm1))
			pair_lut[fp_idx] = y; pair_seen[fp_idx] = true

			for wi in 0 ..< N_WIN {
				idx6 := u8((x24 >> WIN_OFFSETS[wi]) & 63)
				// PW main
				pb, pok := pw_pred(&sc.pw_win[wi], idx6)
				if pok { if pb != y { win_loss[wi] += 1 } } else { win_loss[wi] += 1 }
				pw_upd(&sc.pw_win[wi], idx6, y, &basis, k_bas)

				// Synapse-Law close to Forage: fits all 3 Forage windows when NEAR, only offset 0 when FAR!
				if use_syn && (syn_near_frg || wi == 0) {
					v := slice6_to_vec(idx6)
					if syn_node_observe(&sc.syn_win[wi], v, y, dict) {
						row.syn_fits += 1
					}
					sb, sok := syn_node_eval(&sc.syn_win[wi], v, &row.syn_planes_rd, &row.syn_planes_tot)
					if sok { if sb != y { syn_loss[wi] += 1 } } else { syn_loss[wi] += 1 }
				}

				// Residual GW -> PW
				if sc.gw_main.phase >= 1 {
					r_y := y ~ g_bit
					rb, rok := pw_pred(&sc.pw_res_gw[wi], idx6)
					if rok { if rb != r_y { rgw_loss[wi] += 1 } } else { rgw_loss[wi] += 1 }
					pw_upd(&sc.pw_res_gw[wi], idx6, r_y, &basis, k_bas)
				}

				// Residual SYN -> PW (coupled right beside Forage!)
				if syn_near_frg && syn_ok {
					r_y := y ~ syn_b
					rb, rok := pw_pred(&sc.pw_res_syn[wi], idx6)
					if rok { if rb != r_y { rsyn_loss[wi] += 1 } } else { rsyn_loss[wi] += 1 }
					pw_upd(&sc.pw_res_syn[wi], idx6, r_y, &basis, k_bas)
				}
			}

			// Forage Q16 + Synapse MoE Certified Bitplane Top-1 Router every 16 ticks!
			if (t & 15) == 15 {
				ws: [N_WIN]int
				_, bw, _ := frg.compute_hyp_weights_q16(win_loss[:], 512, false, ws[:])
				if bw >= 0 && bw < N_WIN { act_pw_win = u8(bw) }
				for wi in 0 ..< N_WIN { win_loss[wi] = win_loss[wi] >> 1 }

				rws: [N_WIN]int
				_, rbw, _ := frg.compute_hyp_weights_q16(rgw_loss[:], 512, false, rws[:])
				if rbw >= 0 && rbw < N_WIN { act_rgw_win = u8(rbw) }
				for wi in 0 ..< N_WIN { rgw_loss[wi] = rgw_loss[wi] >> 1 }

				if syn_near_frg {
					// Use Synapse's certified bitplane Top-1 MoE router on mean-centered Forage window scores!
					mean_l := (syn_loss[0] + syn_loss[1] + syn_loss[2]) / 3
					scores: [N_WIN]int
					for wi in 0 ..< N_WIN {
						s := (mean_l - syn_loss[wi]) * 8
						if s > 120  { s = 120 }
						if s < -120 { s = -120 }
						scores[wi] = s
					}
					mr := syn.moe_route_topk_certified(dict.moe_row[:], 1, scores[:], 8)
					row.syn_planes_rd  += u64(mr.ops_u32)
					row.syn_planes_tot += u64(N_WIN * 8)
					for wi in u8(0) ..< N_WIN {
						if (mr.result_u64 & (u64(1) << wi)) != 0 { act_syn_win = wi; break }
					}
					for wi in 0 ..< N_WIN { syn_loss[wi] = syn_loss[wi] >> 1 }

					sws: [N_WIN]int
					_, sbw, _ := frg.compute_hyp_weights_q16(rsyn_loss[:], 512, false, sws[:])
					if sbw >= 0 && sbw < N_WIN { act_rsyn_win = u8(sbw) }
					for wi in 0 ..< N_WIN { rsyn_loss[wi] = rsyn_loss[wi] >> 1 }
				}
			}

			// Homeo-Law adaptive Schmitt hysteresis for Boiling Frog escape
			if pw_ok {
				is_err := 1 if (pw_b != y) else 0
				if hm.schmitt_step(&pw_schm, is_err, 40, true) && pw_schm.current == 1 {
					for wi in 0 ..< N_WIN { sc.pw_win[wi] = {}; win_loss[wi] = 0 }
					pw_schm = hm.start(0)
				}
			}

			for j in 0 ..< 6 {
				win_hits[j] = (win_hits[j] << 1) | u64(p_org[j] == y_pm1)
				buf_p[j][buf_at] = p_org[j]
			}
			buf_y[buf_at] = y_pm1
			buf_at += 1
			if buf_at == SHAP_WIN { buf_at = 0 }

			// Exact integer Shapley + Rent-Gated Self-Wiring!
			if t >= SHAP_WIN && (t & 31) == 31 {
				sl := [6][]i32{buf_p[0][:], buf_p[1][:], buf_p[2][:], buf_p[3][:], buf_p[4][:], buf_p[5][:]}
				cred_r = crd.shapley_credit_exact_int(sl[:], buf_y[:], phi[:], cred_r)

				if t >= 128 {
					best_s_h := u32(0); best_s_j := -1
					for j in 0 ..< 4 {
						if j == 3 && !use_syn { continue }
						h := pc.pc_popcnt16(u16(win_hits[j] & 0xFFFF)) +
						     pc.pc_popcnt16(u16((win_hits[j] >> 16) & 0xFFFF)) +
						     pc.pc_popcnt16(u16((win_hits[j] >> 32) & 0xFFFF)) +
						     pc.pc_popcnt16(u16((win_hits[j] >> 48) & 0xFFFF))
						if h > best_s_h { best_s_h = h; best_s_j = j }
					}
					best_r_h := u32(0); best_r_j := -1
					for j in 4 ..< 6 {
						if j == 5 && !syn_near_frg { continue }
						h := pc.pc_popcnt16(u16(win_hits[j] & 0xFFFF)) +
						     pc.pc_popcnt16(u16((win_hits[j] >> 16) & 0xFFFF)) +
						     pc.pc_popcnt16(u16((win_hits[j] >> 32) & 0xFFFF)) +
						     pc.pc_popcnt16(u16((win_hits[j] >> 48) & 0xFFFF))
						if h > best_r_h { best_r_h = h; best_r_j = j }
					}

					if best_r_j >= 0 && best_r_h >= 44 && best_r_h >= best_s_h + 3 {
						mode = Edge_Mode(best_r_j + 1)
						k_active = 112
					} else if best_s_j >= 0 && best_s_h >= 44 {
						mode = Edge_Mode(best_s_j + 1)
						k_active = 112
					} else {
						mode = .CLAD_K2
						k_active = 2
					}
				}
			}
		}
		row.edge_counts[mode] += 1
		k_sum += u64(k_active)
	}

	row.acc_pm        = pc.pc_permille(hits, tot)
	row.late_pm       = pc.pc_permille(lhits, ltot)
	row.mean_k_active = u32(k_sum / SEEDS)
	return row
}
