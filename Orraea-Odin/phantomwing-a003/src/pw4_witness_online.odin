package phantomwing_a003

// ============================================================================
// Hillclimbed C3 (Active SPRT Margin-Gated Witness), C4 (Autonomous Macro Forge),
// and C5 (Adaptive-Horizon Archive)
//   - C3 Upgrade: Active disagreement targeting over full unobserved pool with
//     Wald SPRT margin (high accuracy AND near-zero false promotions!).
// Zero floats, zero `do`, zero `/` or `%`, zero warm heap allocations.
// ============================================================================

import pw "../../phantomwing/src"

PW4_Arb_Outcome :: struct {
	chosen_tt: u64,
	promoted:  bool,
	abstained: bool,
	queries:   int,
	margin:    i32,
	belnap:    u8,
}

// Active SPRT witness arbiter: draws <= budget probes strictly from avail_mask & (act ^ chal)
// and promotes ONLY on decisive witness margin (never targetfit fallback!).
pw4_arbitrate_pair_sprt :: proc "contextless" (
	active_tt: u32,
	chal_tt: u32,
	avail_mask: u32,
	truth: u32,
	budget: int,
	channel: u8,
	min_margin: i32,
	rng: ^PW4_Rng,
) -> (out: PW4_Arb_Outcome) {
	if active_tt == chal_tt {
		out.chosen_tt = u64(active_tt); out.belnap = pw.PW_BELNAP_TRUE
		return out
	}
	if channel == pw.PW_WIT_CLOSED || channel == pw.PW_WIT_SHARED_SOURCE {
		out.chosen_tt = u64(active_tt); out.abstained = true
		out.belnap = pw.PW_BELNAP_NEITHER if channel == pw.PW_WIT_CLOSED else pw.PW_BELNAP_CONTESTED
		return out
	}
	diff := avail_mask & (active_tt ~ chal_tt)
	if diff == 0 {
		out.chosen_tt = u64(active_tt); out.abstained = true; out.belnap = pw.PW_BELNAP_NEITHER
		return out
	}

	score_ch: i32 = 0
	rem := diff
	for _ in 0 ..< budget {
		if rem == 0 { break }
		q := rem & (~rem + 1)
		rem &= rem - 1
		out.queries += 1
		obs := truth & q
		if channel == pw.PW_WIT_NOISY_10 && pw4_rng_range(rng, 10) == 0 { obs ~= q }
		if (chal_tt & q) == obs { score_ch += 1 } else { score_ch -= 1 }
		if score_ch >= min_margin || -score_ch >= min_margin { break }
	}
	out.margin = score_ch
	if score_ch >= min_margin {
		out.chosen_tt = u64(chal_tt); out.promoted = true; out.belnap = pw.PW_BELNAP_TRUE
	} else if -score_ch >= min_margin {
		out.chosen_tt = u64(active_tt); out.belnap = pw.PW_BELNAP_FALSE
	} else {
		out.chosen_tt = u64(active_tt); out.abstained = true; out.belnap = pw.PW_BELNAP_CONTESTED
	}
	return out
}

// ---- Autonomous Wake-Sleep Macro Miner (zero hard-coded macros!) ----
PW4_MINE_CAP :: 64

PW4_Macro_Miner :: struct {
	sigs:   [PW4_MINE_CAP]u64,
	freq:   [PW4_MINE_CAP]u16,
	gain:   [PW4_MINE_CAP]u16,
	count:  int,
	bank:   [2]u64,
	n_bank: int,
}

pw4_miner_reset :: #force_inline proc "contextless" (m: ^PW4_Macro_Miner) {
	m.count = 0; m.n_bank = 0
}

@(private)
pw4_is_nontrivial_macro :: proc "contextless" (v: u64) -> bool {
	if v == 0 || v == ~u64(0) { return false }
	for p in PW4_PINS6 { if v == p || v == ~p { return false } }
	return true
}

pw4_miner_record :: proc "contextless" (m: ^PW4_Macro_Miner, sig: u64, score_gain: u16) {
	if !pw4_is_nontrivial_macro(sig) { return }
	for i in 0 ..< m.count {
		if m.sigs[i] == sig || m.sigs[i] == ~sig {
			m.freq[i] += 1; m.gain[i] += score_gain
			return
		}
	}
	if m.count < PW4_MINE_CAP {
		m.sigs[m.count] = sig; m.freq[m.count] = 1; m.gain[m.count] = score_gain
		m.count += 1
	}
}

pw4_wake_harvest_task :: proc "contextless" (
	m: ^PW4_Macro_Miner,
	y_obs: u64,
	mask: u64,
	tbl: ^PW4_Table64,
	bill: ^u64,
) {
	y := y_obs & mask
	interm: [8]u64
	ni := 0
	_, _ = pw4_beam6(y, mask, nil, 0, tbl, bill, &interm, &ni)
	for i in 0 ..< ni { pw4_miner_record(m, interm[i], 1) }

	for i in 0 ..< 6 {
		for j in (i + 1) ..< 6 {
			rem4: [4]u64
			r4 := 0
			for k in 0 ..< 6 { if k != i && k != j { rem4[r4] = PW4_PINS6[k]; r4 += 1 } }
			bas4: [PW4_RM2_MAX_BAS]u64
			k4 := pw4_build_rm2_basis(rem4[:], 4, ~u64(0), &bas4)
			g_and := PW4_PINS6[i] & PW4_PINS6[j]
			g_or  := PW4_PINS6[i] | PW4_PINS6[j]
			rm_x := pw4_solve_rm2(y ~ g_and, mask, bas4[:k4], k4)
			bill^ += rm_x.bill_ops
			if rm_x.exact_unique { pw4_miner_record(m, rm_x.tt, 8) }
			if y != 0 && (y & ~g_or) == 0 {
				rm_a := pw4_solve_rm2(y, mask & g_or, bas4[:k4], k4)
				bill^ += rm_a.bill_ops
				if rm_a.exact_unique { pw4_miner_record(m, rm_a.tt, 8) }
			}
			if (mask ~ y) != 0 && ((mask ~ y) & g_and) == 0 {
				rm_o := pw4_solve_rm2(y, mask & ~g_and, bas4[:k4], k4)
				bill^ += rm_o.bill_ops
				if rm_o.exact_unique { pw4_miner_record(m, rm_o.tt, 8) }
			}
		}
	}
}

pw4_sleep_consolidate :: proc "contextless" (m: ^PW4_Macro_Miner) {
	m.n_bank = 0
	used: [PW4_MINE_CAP]u8
	for _ in 0 ..< 2 {
		bi, bs := -1, 0
		for i in 0 ..< m.count {
			if used[i] != 0 || m.freq[i] < 2 { continue }
			sc := int(m.freq[i]) * 16 + int(m.gain[i])
			if sc > bs { bs = sc; bi = i }
		}
		if bi < 0 { break }
		used[bi] = 1
		m.bank[m.n_bank] = m.sigs[bi]
		m.n_bank += 1
	}
}

// ---- Adaptive-Horizon 4-Slot Online Archive ----
PW4_Online_Stats :: struct {
	plain_ret_e32:   u64,
	rec_ret_e32:     u64,
	a001_ut_ret_e32: u64,
	adap_ret_e32:    u64,
	clone_unfam_e32: u64,
	adap_unfam_e32:  u64,
}

@(private) pw4_hdist8 :: #force_inline proc "contextless" (a, b: int) -> int { return pw4_pop32(u32(a ~ b)) }
@(private) pw4_feat6  :: #force_inline proc "contextless" (x, last: u32) -> u32 { return x | (((x & 1) * (x & 2)) << 5) | (((x & 1) * (last & 4)) << 5) }
@(private) pw4_par8   :: #force_inline proc "contextless" (v: u32) -> u32 { return u32(pw4_pop32(v) & 1) }

@(private)
pw4_bank_pick :: proc "contextless" (bank: []int, bn: int, past: ^[256]u64, lab: u64, winner: int, w_loss: int) -> int {
	if bn == 0 { return winner }
	best := winner; best_l := w_loss
	for bi in 0 ..< bn {
		c := bank[bi]
		l := pw4_pop64((past[c] ~ lab) & 0xFFFF)
		if l + 2 <= w_loss && l < best_l { best = c; best_l = l }
	}
	return best
}

pw4_run_online_world :: proc "contextless" (seed: u64, ret_dist: int, drift_ticks: int, st: ^PW4_Online_Stats) {
	rng := pw4_rng_seed(seed)
	used_m: [256]u8
	truth_pool: [192]int
	for i in 0 ..< 192 {
		v := 1 + pw4_rng_range(&rng, 255)
		for used_m[v] != 0 { v += 1; if v >= 256 { v = 1 } }
		used_m[v] = 1; truth_pool[i] = v
	}

	histories: [96]int
	bank_rec, bank_ut, ut_hits, bank_ad, ad_hits, ad_last: [4]int
	n_rec, n_ut, n_ad := 0, 0, 0
	last_seen_seg: [256]int
	for i in 0 ..< 256 { last_seen_seg[i] = -1 }
	ret_ema_q4 := 48
	miss_streak := 0

	past: [256]u64
	lab: u64 = 0
	last_x: u32 = 0
	t_idx := 0
	period := ret_dist + 1
	next_ret := ret_dist

	for seg in 0 ..< 64 {
		is_ret := (seg == next_ret)
		if is_ret { next_ret += period }
		target: int
		if is_ret { target = histories[seg - ret_dist] } else { target = truth_pool[t_idx]; t_idx += 1; if t_idx >= 192 { t_idx = 0 } }
		histories[seg] = target
		prev_target := histories[seg - 1] if seg > 0 else target

		probe_unfam := (seg == 32 && !is_ret)
		clone_past: [256]u64
		clone_lab: u64 = 0; clone_last: u32 = 0
		seg_recorded := false

		for tick := 0; tick < 128; tick += 8 {
			winner, w_score := 0, 999
			for ci in 0 ..< 256 { sc := pw4_pop64(past[ci] ~ lab); if sc < w_score { w_score = sc; winner = ci } }
			w_loss := pw4_pop64((past[winner] ~ lab) & 0xFFFF)

			if w_score <= 10 && w_loss <= 3 && (seg * 128 + tick) >= 64 {
				if !seg_recorded {
					seg_recorded = true
					ps := last_seen_seg[winner]
					if ps >= 0 && seg > ps {
						dist := min(16, seg - ps)
						ret_ema_q4 = ret_ema_q4 - (ret_ema_q4 >> 2) + (dist << 2)
						miss_streak = 0
					} else {
						miss_streak += 1
						if miss_streak >= 4 && ret_ema_q4 < 96 { ret_ema_q4 += 4 }
					}
					last_seen_seg[winner] = seg
				}

				fr := -1
				for i in 0 ..< n_rec { if bank_rec[i] == winner { fr = i; break } }
				if fr >= 0 { for i := fr; i < n_rec - 1; i += 1 { bank_rec[i] = bank_rec[i + 1] }; bank_rec[n_rec - 1] = winner }
				else if n_rec < 4 { bank_rec[n_rec] = winner; n_rec += 1 }
				else { for i in 0 ..< 3 { bank_rec[i] = bank_rec[i + 1] }; bank_rec[3] = winner }

				fu := -1
				for i in 0 ..< n_ut { if bank_ut[i] == winner { fu = i; break } }
				if fu >= 0 { ut_hits[fu] += 2 }
				else if n_ut < 4 { bank_ut[n_ut] = winner; ut_hits[n_ut] = 2; n_ut += 1 }
				else {
					ev, es := 0, 1_000_000
					for i in 0 ..< 4 {
						md := 9
						for j in 0 ..< 4 { if j != i { d := pw4_hdist8(bank_ut[i], bank_ut[j]); if d < md { md = d } } }
						sc := ut_hits[i] * 4 + md
						if sc < es { es = sc; ev = i }
					}
					bank_ut[ev] = winner; ut_hits[ev] = 2
				}

				long_mode := (ret_ema_q4 > 64)
				fa := -1
				for i in 0 ..< n_ad { if bank_ad[i] == winner { fa = i; break } }
				if fa >= 0 { ad_hits[fa] += 2; ad_last[fa] = seg }
				else if n_ad < 4 { bank_ad[n_ad] = winner; ad_hits[n_ad] = 2; ad_last[n_ad] = seg; n_ad += 1 }
				else if !long_mode {
					ev := 0
					for i in 1 ..< 4 { if ad_last[i] < ad_last[ev] { ev = i } }
					bank_ad[ev] = winner; ad_hits[ev] = 2; ad_last[ev] = seg
				} else {
					ev, es := 0, 1_000_000
					for i in 0 ..< 4 {
						md := 9
						for j in 0 ..< 4 { if j != i { d := pw4_hdist8(bank_ad[i], bank_ad[j]); if d < md { md = d } } }
						sc := ad_hits[i] * 4 + md * 2
						if sc < es { es = sc; ev = i }
					}
					bank_ad[ev] = winner; ad_hits[ev] = 2; ad_last[ev] = seg
				}
			}

			pick_rec := pw4_bank_pick(bank_rec[:], n_rec, &past, lab, winner, w_loss)
			pick_ut  := pw4_bank_pick(bank_ut[:], n_ut, &past, lab, winner, w_loss)
			pick_ad  := pw4_bank_pick(bank_ad[:], n_ad, &past, lab, winner, w_loss)
			for i in 0 ..< n_ut { if bank_ut[i] == pick_ut && pick_ut != winner { ut_hits[i] += 1 } else if ut_hits[i] > 0 && tick == 0 { ut_hits[i] -= 1 } }
			for i in 0 ..< n_ad { if bank_ad[i] == pick_ad && pick_ad != winner { ad_hits[i] += 2; ad_last[i] = seg } else if ad_hits[i] > 0 && tick == 0 { ad_hits[i] -= 1 } }

			c_win, c_sc := 0, 999
			if probe_unfam { for ci in 0 ..< 256 { sc := pw4_pop64(clone_past[ci] ~ clone_lab); if sc < c_sc { c_sc = sc; c_win = ci } } }

			for step in 0 ..< 8 {
				t_in := tick + step
				x := u32(pw4_rng_range(&rng, 64))
				feat := pw4_feat6(x, last_x); last_x = x
				eff := target
				if t_in < drift_ticks && (t_in & 1) == 0 { eff = prev_target }
				clean := pw4_par8(feat & u32(eff))
				if tick < 32 && is_ret {
					if pw4_par8(feat & u32(winner)) == clean   { st.plain_ret_e32 += 1 }
					if pw4_par8(feat & u32(pick_rec)) == clean { st.rec_ret_e32 += 1 }
					if pw4_par8(feat & u32(pick_ut)) == clean  { st.a001_ut_ret_e32 += 1 }
					if pw4_par8(feat & u32(pick_ad)) == clean  { st.adap_ret_e32 += 1 }
				}
				noisy := clean ~ (1 if pw4_rng_range(&rng, 10) == 0 else 0)
				lab = (lab << 1) | u64(noisy)
				for ci in 0 ..< 256 { past[ci] = (past[ci] << 1) | u64(pw4_par8(feat & u32(ci))) }
				if probe_unfam {
					cf := pw4_feat6(x, clone_last); clone_last = x
					if tick < 32 {
						if pw4_par8(cf & u32(c_win)) == clean    { st.clone_unfam_e32 += 1 }
						if pw4_par8(feat & u32(pick_ad)) == clean { st.adap_unfam_e32 += 1 }
					}
					clone_lab = (clone_lab << 1) | u64(noisy)
					for ci in 0 ..< 256 { clone_past[ci] = (clone_past[ci] << 1) | u64(pw4_par8(cf & u32(ci))) }
				}
			}
		}
	}
}
