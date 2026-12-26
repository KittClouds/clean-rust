package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import rs "../src"
import v2 "../v2"
import gw "../../glasswing-tempest-a002/src"

// ============================================================================
// REALITY-SIGMA-A002 · Surgical Subtraction-Paradox Isolation +
// Live Read-Only Glasswing <-> Standalone Sigma_Block 64-Byte Bus Test
//
// Strict custody:
//   - Zero modifications to frozen glasswing-tempest-a002, src/, or v2/.
//   - Zero floating point in any organism computation (zero-float constitution).
//   - Fresh sealed populations:
//       Part 1 (2x2x2 + t3 ablation): 90001..90128
//       Part 2 (capacity_64 & 10^6):  91001..91032 (+ 91999)
//       Part 3 (GW 64 B bus):         92001..92016
// ============================================================================

Env_Item :: struct {
	x:     u32,
	weak:  bool,
	label: u8,
	flip:  bool,
	block: u8,
	idx:   u16,
	trap:  bool,
}

env_shuffle :: proc "contextless" (rng: ^u32, a: []u8) {
	for i := len(a) - 1; i > 0; i -= 1 {
		j := int(rs.sigma_rng_next(rng) % u32(i + 1))
		a[i], a[j] = a[j], a[i]
	}
}

build_ep :: proc(seed: u32, scen: string, buf: []Env_Item) -> int {
	g := seed
	codes: [12]u32
	for i in 0 ..< 12 { codes[i] = rs.sigma_rng_next(&g) }
	if scen == "collision" || scen == "partial" {
		for i in 0 ..< 4 { codes[4 + i] = codes[i] }
	}
	labels: [12]u8
	for grp in 0 ..< 3 {
		y := [4]u8{0, 0, 1, 1}
		env_shuffle(&g, y[:])
		for i in 0 ..< 4 { labels[grp * 4 + i] = y[i] }
	}
	if scen == "collision" || scen == "partial" {
		for i in 0 ..< 4 { labels[4 + i] = 1 - labels[i] }
	}
	if scen == "partial" {
		labels[4] = labels[0]
		labels[5] = labels[1]
	}
	sched := [6]u8{0, 1, 0, 2, 1, 0}
	pos := 0
	for j in 0 ..< 6 {
		blen := 128 + int(rs.sigma_rng_next(&g) % 97)
		b := sched[j]
		for i in 0 ..< blen {
			if pos >= len(buf) { return pos }
			k := int(b) * 4 + int(rs.sigma_rng_next(&g) & 3)
			weak := (rs.sigma_rng_next(&g) & 1) != 0
			x := codes[k]
			is_trap := (scen == "trap") || (scen == "switch" && (j == 1 || j == 3 || j == 5))
			if is_trap {
				x ~= rs.sigma_rng_next(&g) & rs.sigma_rng_next(&g) & rs.sigma_rng_next(&g) & rs.sigma_rng_next(&g)
			}
			flip := (rs.sigma_rng_next(&g) % 10) == 0
			trap := is_trap && ((rs.sigma_rng_next(&g) % 5) == 0)
			buf[pos] = Env_Item{x = x, weak = weak, label = labels[k], flip = flip, block = u8(j), idx = u16(i), trap = trap}
			pos += 1
		}
	}
	return pos
}

// Local per-slot reversible updater parameterized by flip threshold (k=2 vs k=3)
// — zero global switching, zero changes to src/sigma_extensions.odin!
per_slot_teach_thresh :: proc "contextless" (hb: ^rs.History_Bank, core: ^rs.Sigma_Core_State, slot: u8, label: u8, flip_thresh: u8) -> bool {
	k := int(slot)
	v := label & 1
	switched := false
	if rs.sigma_iabs_i8(core.votes[k]) >= 3 {
		pred := (u8(1) if core.votes[k] > 0 else u8(0)) ~ hb.s_sign[k]
		wrong := pred ~ v
		if wrong != 0 {
			hb.s_cnt[k] += 1
		} else {
			hb.s_cnt[k] = 0 if hb.s_cnt[k] <= 2 else (hb.s_cnt[k] - 2)
		}
		if hb.s_cnt[k] >= flip_thresh {
			hb.s_sign[k] ~= 1
			hb.s_cnt[k] = 0
			hb.switches += 1
			switched = true
		} else if wrong != 0 {
			return false
		}
	}
	tv := v ~ hb.s_sign[k]
	core.votes[k] = rs.sigma_sat_i8_7(int(core.votes[k]) + 2 * int(tv) - 1)
	return switched
}

Arm_Cfg :: struct {
	name:        string,
	use_obs:     bool, // V2-I prime-stride true-carry causal selector
	use_rep:     bool, // V2-II in-flight-shielded dual-timescale bank
	use_hist:    bool, // G8 Rung 3 per_slot_reversible
	flip_thresh: u8,   // 2 (original G8 Rung 3) or 3 (noise-hardened)
}

run_factorial_ablation :: proc(b: ^strings.Builder) {
	arms := [9]Arm_Cfg{
		{"A0_ref",      false, false, false, 2},
		{"A1_obs",      true,  false, false, 2},
		{"A2_rep",      false, true,  false, 2},
		{"A3_hist_t2",  false, false, true,  2},
		{"A4_obs_rep",  true,  true,  false, 2},
		{"A5_obs_hist", true,  false, true,  2},
		{"A6_rep_hist", false, true,  true,  2},
		{"A7_clean_t2", true,  true,  true,  2},
		{"A8_clean_t3", true,  true,  true,  3},
	}
	scens := [5]string{"mixed", "trap", "switch", "collision", "partial"}
	buf := make([]Env_Item, 1600)
	defer delete(buf)

	fmt.sbprintf(b, "  \"factorial_ablation\": [\n")
	for sc_i in 0 ..< 5 {
		for ai in 0 ..< 9 {
			cfg := arms[ai]
			tot_n: i64 = 0; tot_h: i64 = 0; tot_c: i64 = 0
			r32: i64 = 0; blk1_h: i64 = 0; blk1_n: i64 = 0
			viols: i64 = 0; stale: i64 = 0; switches: i64 = 0; pc_sum: i64 = 0
			for s := u32(90001); s <= 90128; s += 1 {
				n := build_ep(s, scens[sc_i], buf)
				blk: rs.Sigma_Block
				rs.sigma_block_init(&blk, .Cap, .Wide, 8, s, u64(s), true)
				v2.v2_init_prime_stride_res(&blk.core.residuals)
				sel: v2.V2_Obs_Selector; v2.v2_sel_init(&sel)
				dmeta: v2.V2_Dual_Meta
				hb: rs.History_Bank; rs.hist_init(&hb, .Per_Slot_Reversible if cfg.use_hist else .Single_Destructive)
				srng := s * 5003 + 13
				crng := s * 6151 + 19
				q_s: [9]u8; q_p: [9]u8; q_y: [9]u8; q_g: [9]u16
				qh := 0; qt := 0; qlen := 0
				for t in 0 ..< n {
					it := buf[t]
					use_c := v2.v2_sel_choose(&sel, -1 if cfg.use_obs else 0)
					if use_c { pc_sum += 1 }
					pw := it.weak != it.trap
					p0, p1: u32
					if use_c {
						p0 = rs.sigma_sense_carry_mod32(it.x, pw, &blk.core.residuals)
						p1 = rs.sigma_sense_carry_mod32(it.x, pw, &blk.core.residuals)
					} else {
						p0 = rs.sigma_sense_stochastic_xorshift(it.x, pw, &srng)
						p1 = rs.sigma_sense_stochastic_xorshift(it.x, pw, &srng)
					}
					d := rs.sigma_disagreement(p0, p1)
					exp_n: u8 = 16 if (d > 7 && blk.core.credit >= 7) else 2
					if !rs.sigma_charge_budget(.Cap, &blk.core.credit, exp_n, &blk.core.clocks_spent) {
						blk.counters.budget_viols += 1
					}
					pulses: [16]u32; pulses[0] = p0; pulses[1] = p1
					for k := 2; k < int(exp_n); k += 1 {
						pulses[k] = rs.sigma_sense_carry_mod32(it.x, it.weak, &blk.core.residuals) if use_c else rs.sigma_sense_stochastic_xorshift(it.x, it.weak, &srng)
					}
					z := p0 if exp_n == 2 else rs.sigma_majority_integrate(pulses[:], int(exp_n))
					slot: u8
					if cfg.use_rep {
						slot, _, _ = v2.v2_dual_observe(&blk.core, &dmeta, z, 12, &blk.counters)
					} else {
						slot, _ = rs.sigma_bank_observe(&blk.core, z, .Wide, &blk.counters)
					}
					pred := rs.hist_predict(&hb, &blk.core, slot)
					hit := i64(1) if pred == it.label else i64(0)
					tot_h += hit; tot_n += 1; tot_c += i64(exp_n)
					if it.block == 2 && it.idx < 32 { r32 += hit }
					if it.block == 1 { blk1_h += hit; blk1_n += 1 }
					noisy := it.label ~ (u8(1) if it.flip else u8(0))
					v2.v2_sel_record(&sel, use_c, u8(d))
					q_s[qt] = slot; q_p[qt] = pred; q_y[qt] = noisy; q_g[qt] = blk.core.slot_gen[slot]
					qt = (qt + 1) % 9; qlen += 1
					if qlen > 8 {
						qs := q_s[qh]
						qg := q_g[qh]
						if qg != blk.core.slot_gen[qs] {
							blk.counters.stale_rejected += 1
						} else if cfg.use_hist {
							_ = per_slot_teach_thresh(&hb, &blk.core, qs, q_y[qh], cfg.flip_thresh)
						} else {
							_ = rs.hist_teach(&hb, &blk.core, qs, q_y[qh])
						}
						if cfg.use_rep { v2.v2_dual_release_pin(&dmeta, qs) }
						v2.v2_sel_feedback(&sel, q_p[qh] == q_y[qh], 0)
						qh = (qh + 1) % 9; qlen -= 1
					}
					_ = crng
				}
				viols += i64(blk.counters.budget_viols)
				stale += i64(blk.counters.stale_rejected)
				switches += i64(hb.switches)
			}
			comma := "," if (sc_i * 9 + ai + 1 < 45) else ""
			fmt.sbprintf(b, "    {{\"scenario\":\"%s\",\"arm\":\"%s\",\"acc_bp\":%d,\"ret32_bp\":%d,\"blk1_bp\":%d,\"clocks_x1000\":%d,\"pct_carry_bp\":%d,\"switches\":%d,\"stale\":%d,\"viols\":%d}}%s\n",
				scens[sc_i], cfg.name, tot_h * 10000 / tot_n, r32 * 10000 / (32 * 128),
				blk1_h * 10000 / max(blk1_n, 1), tot_c * 1000 / tot_n, pc_sum * 10000 / tot_n,
				switches, stale, viols, comma)
		}
	}
	fmt.sbprintf(b, "  ],\n")
}

run_capacity_and_1m :: proc(b: ^strings.Builder) {
	arms := [4]Arm_Cfg{
		{"A0_ref",      false, false, false, 2},
		{"A2_rep",      false, true,  false, 2},
		{"A7_clean_t2", true,  true,  true,  2},
		{"A8_clean_t3", true,  true,  true,  3},
	}
	fmt.sbprintf(b, "  \"capacity_64_sweep\": [\n")
	for ai in 0 ..< 4 {
		cfg := arms[ai]
		tot_n: i64 = 0; tot_h: i64 = 0; ret_h: i64 = 0; ret_n: i64 = 0; repl: i64 = 0; stale: i64 = 0
		for s := u32(91001); s <= 91032; s += 1 {
			g := s
			codes: [64]u32; labels: [64]u8
			for i in 0 ..< 64 { codes[i] = rs.sigma_rng_next(&g); labels[i] = u8(i & 1) }
			blk: rs.Sigma_Block
			rs.sigma_block_init(&blk, .Cap, .Grow, 8, s, u64(s), true)
			v2.v2_init_prime_stride_res(&blk.core.residuals)
			sel: v2.V2_Obs_Selector; v2.v2_sel_init(&sel)
			dmeta: v2.V2_Dual_Meta
			hb: rs.History_Bank; rs.hist_init(&hb, .Per_Slot_Reversible if cfg.use_hist else .Single_Destructive)
			srng := s * 1009 + 7
			q_s: [9]u8; q_p: [9]u8; q_y: [9]u8; q_g: [9]u16; qh := 0; qt := 0; qlen := 0
			for t in 0 ..< 2048 {
				k_idx := 0
				if t < 512 || t >= 1536 {
					k_idx = int(rs.sigma_rng_next(&g) & 15)
				} else {
					base := (((t - 512) / 128) * 16) & 63
					k_idx = (base + int(rs.sigma_rng_next(&g) & 15)) & 63
				}
				weak := (rs.sigma_rng_next(&g) & 1) != 0
				use_c := v2.v2_sel_choose(&sel, -1 if cfg.use_obs else 0)
				p0, p1: u32
				if use_c {
					p0 = rs.sigma_sense_carry_mod32(codes[k_idx], weak, &blk.core.residuals)
					p1 = rs.sigma_sense_carry_mod32(codes[k_idx], weak, &blk.core.residuals)
				} else {
					p0 = rs.sigma_sense_stochastic_xorshift(codes[k_idx], weak, &srng)
					p1 = rs.sigma_sense_stochastic_xorshift(codes[k_idx], weak, &srng)
				}
				d := rs.sigma_disagreement(p0, p1)
				exp_n: u8 = 16 if (d > 7 && blk.core.credit >= 7) else 2
				_ = rs.sigma_charge_budget(.Cap, &blk.core.credit, exp_n, &blk.core.clocks_spent)
				pulses: [16]u32; pulses[0] = p0; pulses[1] = p1
				for k := 2; k < int(exp_n); k += 1 {
					pulses[k] = rs.sigma_sense_carry_mod32(codes[k_idx], weak, &blk.core.residuals) if use_c else rs.sigma_sense_stochastic_xorshift(codes[k_idx], weak, &srng)
				}
				z := p0 if exp_n == 2 else rs.sigma_majority_integrate(pulses[:], int(exp_n))
				slot: u8; rep: bool
				if cfg.use_rep {
					slot, rep, _ = v2.v2_dual_observe(&blk.core, &dmeta, z, 10, &blk.counters)
				} else {
					slot, rep = rs.sigma_bank_observe(&blk.core, z, .Grow, &blk.counters)
				}
				if rep { repl += 1 }
				pred := rs.hist_predict(&hb, &blk.core, slot)
				if pred == labels[k_idx] {
					tot_h += 1
					if t >= 1536 { ret_h += 1 }
				}
				tot_n += 1
				if t >= 1536 { ret_n += 1 }
				noisy := labels[k_idx] ~ (u8(1) if (rs.sigma_rng_next(&g) % 10) == 0 else u8(0))
				v2.v2_sel_record(&sel, use_c, u8(d))
				q_s[qt] = slot; q_p[qt] = pred; q_y[qt] = noisy; q_g[qt] = blk.core.slot_gen[slot]
				qt = (qt + 1) % 9; qlen += 1
				if qlen > 8 {
					qs := q_s[qh]
					if q_g[qh] != blk.core.slot_gen[qs] {
						blk.counters.stale_rejected += 1
					} else if cfg.use_hist {
						_ = per_slot_teach_thresh(&hb, &blk.core, qs, q_y[qh], cfg.flip_thresh)
					} else {
						_ = rs.hist_teach(&hb, &blk.core, qs, q_y[qh])
					}
					if cfg.use_rep { v2.v2_dual_release_pin(&dmeta, qs) }
					v2.v2_sel_feedback(&sel, q_p[qh] == q_y[qh], 0)
					qh = (qh + 1) % 9; qlen -= 1
				}
			}
			stale += i64(blk.counters.stale_rejected)
		}
		comma := "," if ai + 1 < 4 else ""
		fmt.sbprintf(b, "    {{\"arm\":\"%s\",\"acc_bp\":%d,\"return_bp\":%d,\"replacements\":%d,\"stale\":%d}}%s\n",
			cfg.name, tot_h * 10000 / tot_n, ret_h * 10000 / ret_n, repl, stale, comma)
	}

	// 1,000,000-step sustained run for A8_clean_t3!
	fmt.sbprintf(b, "  ],\n  \"horizon_1m_a8_clean_t3\": ")
	H := 1000000
	g: u32 = 91999
	codes: [64]u32; labels: [64]u8
	for i in 0 ..< 64 { codes[i] = rs.sigma_rng_next(&g); labels[i] = u8(i & 1) }
	blk: rs.Sigma_Block
	rs.sigma_block_init(&blk, .Cap, .Grow, 8, 91999, 91999, true)
	v2.v2_init_prime_stride_res(&blk.core.residuals)
	sel: v2.V2_Obs_Selector; v2.v2_sel_init(&sel)
	dmeta: v2.V2_Dual_Meta
	hb: rs.History_Bank; rs.hist_init(&hb, .Per_Slot_Reversible)
	srng: u32 = 91999 * 31
	q_s: [9]u8; q_p: [9]u8; q_y: [9]u8; q_g: [9]u16; qh := 0; qt := 0; qlen := 0
	hits: i64 = 0; tq_h: i64 = 0; tq_n: i64 = 0
	t0 := time.now()
	for t in 0 ..< H {
		base := ((t / 256) * 8) & 63
		k_idx := (base + int(rs.sigma_rng_next(&g) & 15)) & 63
		weak := (rs.sigma_rng_next(&g) & 1) != 0
		use_c := v2.v2_sel_choose(&sel, -1)
		p0, p1: u32
		if use_c {
			p0 = rs.sigma_sense_carry_mod32(codes[k_idx], weak, &blk.core.residuals)
			p1 = rs.sigma_sense_carry_mod32(codes[k_idx], weak, &blk.core.residuals)
		} else {
			p0 = rs.sigma_sense_stochastic_xorshift(codes[k_idx], weak, &srng)
			p1 = rs.sigma_sense_stochastic_xorshift(codes[k_idx], weak, &srng)
		}
		d := rs.sigma_disagreement(p0, p1)
		exp_n: u8 = 16 if (d > 7 && blk.core.credit >= 7) else 2
		_ = rs.sigma_charge_budget(.Cap, &blk.core.credit, exp_n, &blk.core.clocks_spent)
		pulses: [16]u32; pulses[0] = p0; pulses[1] = p1
		for k := 2; k < int(exp_n); k += 1 {
			pulses[k] = rs.sigma_sense_carry_mod32(codes[k_idx], weak, &blk.core.residuals) if use_c else rs.sigma_sense_stochastic_xorshift(codes[k_idx], weak, &srng)
		}
		z := p0 if exp_n == 2 else rs.sigma_majority_integrate(pulses[:], int(exp_n))
		slot, _, _ := v2.v2_dual_observe(&blk.core, &dmeta, z, 10, &blk.counters)
		pred := rs.hist_predict(&hb, &blk.core, slot)
		if pred == labels[k_idx] {
			hits += 1
			if t >= 750000 { tq_h += 1 }
		}
		if t >= 750000 { tq_n += 1 }
		noisy := labels[k_idx] ~ (u8(1) if (rs.sigma_rng_next(&g) % 10) == 0 else u8(0))
		v2.v2_sel_record(&sel, use_c, u8(d))
		q_s[qt] = slot; q_p[qt] = pred; q_y[qt] = noisy; q_g[qt] = blk.core.slot_gen[slot]
		qt = (qt + 1) % 9; qlen += 1
		if qlen > 8 {
			qs := q_s[qh]
			if q_g[qh] != blk.core.slot_gen[qs] {
				blk.counters.stale_rejected += 1
			} else {
				_ = per_slot_teach_thresh(&hb, &blk.core, qs, q_y[qh], 3)
			}
			v2.v2_dual_release_pin(&dmeta, qs)
			v2.v2_sel_feedback(&sel, q_p[qh] == q_y[qh], 0)
			qh = (qh + 1) % 9; qlen -= 1
		}
	}
	el_ms := time.duration_seconds(time.diff(t0, time.now())) * 1000.0
	fmt.sbprintf(b, "{{\"overall_bp\":%d,\"tail_q_bp\":%d,\"replacements\":%d,\"stale\":%d,\"pins_blocked\":%d,\"switches\":%d,\"viols\":%d,\"elapsed_ms\":%.2f}},\n",
		hits * 10000 / i64(H), tq_h * 10000 / tq_n, blk.counters.replacements, blk.counters.stale_rejected, dmeta.pins_blocked, hb.switches, blk.counters.budget_viols, el_ms)
}

// ── Part 3 · Live Read-Only Glasswing <-> Standalone Sigma_Block 64 B Bus ────

run_glasswing_bus_64 :: proc(b: ^strings.Builder) {
	// Zero-interference custody check + real causal anomaly/error-prediction shadow task!
	// Glasswing runs canonical 4-episode Tempest shifting stream (640 ticks/ep = 2560 ticks).
	// Sigma_Block sees ONLY 64 B Sigma_Block_Bus_64 frames (ZERO access to GW private state!).
	N_SEEDS :: 16
	tw_alone: gw.GW_TinyWing
	tw_bus: gw.GW_TinyWing

	zero_interf_mismatches := 0
	total_ticks: i64 = 0
	gw_bit0_err_tot: i64 = 0
	sigma_pred_hits: i64 = 0
	sigma_maj_hits: i64 = 0
	post_shift_n: i64 = 0; post_shift_gw_err: i64 = 0; post_shift_sig_alert: i64 = 0
	steady_n: i64 = 0; steady_gw_err: i64 = 0; steady_sig_alert: i64 = 0
	return_frames_valid := 0
	tot_bus_frames: i64 = 0
	tot_viols: i64 = 0
	tot_stale: i64 = 0

	// Confusion matrix for Sigma predicting Glasswing bit-0 errors strictly from 64 B bus!
	tp: i64 = 0; fp: i64 = 0; fn: i64 = 0; tn: i64 = 0
	gw_el_ns: f64 = 0
	sig_el_ns: f64 = 0

	for si in 0 ..< N_SEEDS {
		seed := u32(92001 + si)
		// Run 1: Glasswing strictly ALONE to record baseline digest + shifts!
		r1 := gw.GW_Rng{x = seed * 775729}
		a1, b1: gw.GW_Pool
		gw.gw_pool_init(&a1, &r1, 5)
		gw.gw_pool_init(&b1, &r1, 5)
		p1: [2][2]gw.GW_Program
		for i in 0 ..< 2 {
			for j in 0 ..< 2 { gw.gw_program_init(&p1[i][j], &r1, false, 0) }
		}
		mix1 := gw.gw_rng_next(&r1) & 4095
		for gw.gw_pop32(mix1) != 6 { mix1 = gw.gw_rng_next(&r1) & 4095 }
		gw.gw_tw_reset(&tw_alone, true, true, true, true)
		h_alone: u64 = 0x9200_A10E_0000_0001
		which := [4]u32{0, 4095, mix1, 4095 ~ mix1}
		for ep in 0 ..< 4 {
			newp := 1 if (ep == 2 || ep == 3) else 0
			for _ in 0 ..< 640 {
				x := gw.gw_rng_next(&r1) & 0xFFFFFF
				c := gw.gw_rng_pick(&r1, 2)
				y := gw.gw_program_label(&p1[newp][c], x, &a1, &b1, which[ep])
				pr := gw.gw_tw_step(&tw_alone, x, c, y)
				h_alone = gw.gw_mix64(h_alone, u64(pr.word) | (u64(pr.agreed) << 20))
			}
		}

		// Run 2: Exact same stream with standalone Sigma_Block (A8_clean_t3) listening on 64 B bus!
		r2 := gw.GW_Rng{x = seed * 775729}
		a2, b2: gw.GW_Pool
		gw.gw_pool_init(&a2, &r2, 5)
		gw.gw_pool_init(&b2, &r2, 5)
		p2: [2][2]gw.GW_Program
		for i in 0 ..< 2 {
			for j in 0 ..< 2 { gw.gw_program_init(&p2[i][j], &r2, false, 0) }
		}
		mix2 := gw.gw_rng_next(&r2) & 4095
		for gw.gw_pop32(mix2) != 6 { mix2 = gw.gw_rng_next(&r2) & 4095 }
		gw.gw_tw_reset(&tw_bus, true, true, true, true)
		h_bus: u64 = 0x9200_A10E_0000_0001

		blk: rs.Sigma_Block
		rs.sigma_block_init(&blk, .Cap, .Wide, 8, seed, u64(seed), true)
		v2.v2_init_prime_stride_res(&blk.core.residuals)
		sel: v2.V2_Obs_Selector; v2.v2_sel_init(&sel)
		dmeta: v2.V2_Dual_Meta
		hb: rs.History_Bank; rs.hist_init(&hb, .Per_Slot_Reversible)
		srng := seed * 9973 + 17
		q_s: [9]u8; q_p: [9]u8; q_y: [9]u8; q_g: [9]u16; qh := 0; qt := 0; qlen := 0

		for ep in 0 ..< 4 {
			newp := 1 if (ep == 2 || ep == 3) else 0
			for ti in 0 ..< 640 {
				x := gw.gw_rng_next(&r2) & 0xFFFFFF
				c := gw.gw_rng_pick(&r2, 2)
				y := gw.gw_program_label(&p2[newp][c], x, &a2, &b2, which[ep])

				tg0 := time.now()
				pr := gw.gw_tw_step(&tw_bus, x, c, y)
				gw_el_ns += time.duration_seconds(time.diff(tg0, time.now())) * 1e9
				h_bus = gw.gw_mix64(h_bus, u64(pr.word) | (u64(pr.agreed) << 20))

				// Construct strictly causal read-only 64 B bus frame: Glasswing(0) -> Sigma(3).
				// Zero Glasswing private weights, shelters, dict, or CUSUM fields exposed!
				bus_word := (x & 0xFFFFFF) | ((pr.word & 1) << 24) | ((pr.agreed & 1) << 25) | (u32(c & 1) << 26)
				// Also encode bit-agreement fraction hint (missing_hyp > 0) purely from GW_Pred!
				if pr.missing_hyp > 0 { bus_word |= (1 << 27) }
				in_frame := rs.Sigma_Block_Bus_64{
					magic       = rs.SIGMA_POLICY_ID,
					src_tile    = 0, // CS_TILE_GLASSWING
					dst_tile    = rs.SIGMA_TILE_ID,
					msg_kind    = 0, // PREDICT observation
					pred_bit    = u8(pr.word & 1),
					tick        = u32(ep * 640 + ti),
					obs_word    = bus_word,
					flags       = u16(pr.agreed & 1) | (u16(1 if pr.missing_hyp > 0 else 0) << 1),
					lineage_tag = u64(seed),
				}
				tot_bus_frames += 1

				// Target for Sigma shadow sentinel: predict whether Glasswing missed bit 0!
				gw_err := u8(1) if ((pr.word & 1) != (y & 1)) else u8(0)
				gw_bit0_err_tot += i64(gw_err)

				ts0 := time.now()
				// Feed in_frame.obs_word into standalone Sigma_Block (weak=true when GW disagreed/missing!)
				gw_uncertain := (in_frame.flags != 1)
				use_c := v2.v2_sel_choose(&sel, -1)
				p0, p1_s: u32
				if use_c {
					p0 = rs.sigma_sense_carry_mod32(in_frame.obs_word, gw_uncertain, &blk.core.residuals)
					p1_s = rs.sigma_sense_carry_mod32(in_frame.obs_word, gw_uncertain, &blk.core.residuals)
				} else {
					p0 = rs.sigma_sense_stochastic_xorshift(in_frame.obs_word, gw_uncertain, &srng)
					p1_s = rs.sigma_sense_stochastic_xorshift(in_frame.obs_word, gw_uncertain, &srng)
				}
				d := rs.sigma_disagreement(p0, p1_s)
				exp_n: u8 = 16 if (d > 7 && blk.core.credit >= 7) else 2
				_ = rs.sigma_charge_budget(.Cap, &blk.core.credit, exp_n, &blk.core.clocks_spent)
				pulses: [16]u32; pulses[0] = p0; pulses[1] = p1_s
				for k := 2; k < int(exp_n); k += 1 {
					pulses[k] = rs.sigma_sense_carry_mod32(in_frame.obs_word, gw_uncertain, &blk.core.residuals) if use_c else rs.sigma_sense_stochastic_xorshift(in_frame.obs_word, gw_uncertain, &srng)
				}
				z := p0 if exp_n == 2 else rs.sigma_majority_integrate(pulses[:], int(exp_n))
				slot, _, _ := v2.v2_dual_observe(&blk.core, &dmeta, z, 12, &blk.counters)
				spred := rs.hist_predict(&hb, &blk.core, slot)
				blk.core.last_word = z
				blk.core.last_slot = slot
				blk.core.last_pred = spred
				blk.core.last_exposure = exp_n
				blk.core.last_disagreement = u8(d)
				blk.core.tick += 1

				// Emit return 64 B bus frame Sigma(3) -> Glasswing(0) (read-only telemetry; GW untouched!)
				ret_frame := rs.sigma_block_emit_bus_frame(&blk, 0, 2)
				if ret_frame.src_tile == rs.SIGMA_TILE_ID && ret_frame.dst_tile == 0 && ret_frame.magic == rs.SIGMA_POLICY_ID {
					return_frames_valid += 1
				}

				// Causal delayed teaching (delay = 8) using GW's realized error bit!
				v2.v2_sel_record(&sel, use_c, u8(d))
				q_s[qt] = slot; q_p[qt] = spred; q_y[qt] = gw_err; q_g[qt] = blk.core.slot_gen[slot]
				qt = (qt + 1) % 9; qlen += 1
				if qlen > 8 {
					qs := q_s[qh]
					if q_g[qh] != blk.core.slot_gen[qs] {
						blk.counters.stale_rejected += 1
					} else {
						_ = per_slot_teach_thresh(&hb, &blk.core, qs, q_y[qh], 3)
					}
					v2.v2_dual_release_pin(&dmeta, qs)
					v2.v2_sel_feedback(&sel, q_p[qh] == q_y[qh], 0)
					qh = (qh + 1) % 9; qlen -= 1
				}
				sig_el_ns += time.duration_seconds(time.diff(ts0, time.now())) * 1e9

				total_ticks += 1
				if spred == gw_err { sigma_pred_hits += 1 }
				if gw_err == 0 { sigma_maj_hits += 1 }
				if spred == 1 && gw_err == 1 { tp += 1 }
				else if spred == 1 && gw_err == 0 { fp += 1 }
				else if spred == 0 && gw_err == 1 { fn += 1 }
				else { tn += 1 }
				if ep > 0 && ti < 32 {
					post_shift_n += 1
					post_shift_gw_err += i64(gw_err)
					post_shift_sig_alert += i64(spred)
				} else if ti >= 200 {
					steady_n += 1
					steady_gw_err += i64(gw_err)
					steady_sig_alert += i64(spred)
				}
			}
		}
		if h_alone != h_bus || tw_alone.shifts != tw_bus.shifts {
			zero_interf_mismatches += 1
		}
		tot_viols += i64(blk.counters.budget_viols)
		tot_stale += i64(blk.counters.stale_rejected)
	}

	fmt.sbprintf(b, "  \"glasswing_bus_64\": {{\n")
	fmt.sbprintf(b, "    \"seeds\": \"92001..92016\", \"total_ticks\": %d,\n", total_ticks)
	fmt.sbprintf(b, "    \"bus_frame_bytes\": %d, \"gw_tinywing_bytes\": %d, \"sigma_core_bytes\": %d,\n",
		size_of(rs.Sigma_Block_Bus_64), size_of(gw.GW_TinyWing), size_of(rs.Sigma_Core_State))
	fmt.sbprintf(b, "    \"zero_interference_mismatches\": %d,\n", zero_interf_mismatches)
	fmt.sbprintf(b, "    \"return_frames_valid\": %d, \"total_bus_frames\": %d,\n", return_frames_valid, tot_bus_frames)
	fmt.sbprintf(b, "    \"gw_bit0_err_rate_bp\": %d, \"maj_baseline_bp\": %d, \"sigma_err_pred_acc_bp\": %d,\n",
		gw_bit0_err_tot * 10000 / total_ticks, sigma_maj_hits * 10000 / total_ticks, sigma_pred_hits * 10000 / total_ticks)
	fmt.sbprintf(b, "    \"confusion\": {{\"tp\":%d,\"fp\":%d,\"fn\":%d,\"tn\":%d}},\n", tp, fp, fn, tn)
	fmt.sbprintf(b, "    \"post_shift_32\": {{\"gw_err_bp\":%d,\"sigma_alert_bp\":%d}},\n",
		post_shift_gw_err * 10000 / max(post_shift_n, 1), post_shift_sig_alert * 10000 / max(post_shift_n, 1))
	fmt.sbprintf(b, "    \"steady_200_640\": {{\"gw_err_bp\":%d,\"sigma_alert_bp\":%d}},\n",
		steady_gw_err * 10000 / max(steady_n, 1), steady_sig_alert * 10000 / max(steady_n, 1))
	fmt.sbprintf(b, "    \"budget_viols\": %d, \"stale_rejected\": %d,\n", tot_viols, tot_stale)
	fmt.sbprintf(b, "    \"gw_ns_per_tick\": %.1f, \"sigma_ns_per_tick\": %.1f\n",
		gw_el_ns / f64(total_ticks), sig_el_ns / f64(total_ticks))
	fmt.sbprintf(b, "  }}\n")
}

main :: proc() {
	out_path := os.args[1] if len(os.args) >= 2 else "C:/orraea-odin-target/reality-sigma/a002/REALITY-SIGMA-A002-RESULTS.json"
	b: strings.Builder
	strings.builder_init(&b)
	defer strings.builder_destroy(&b)

	fmt.sbprintf(&b, "{{\n  \"schema\": \"REALITY-SIGMA-A002-RESULTS-V01\",\n")
	run_factorial_ablation(&b)
	run_capacity_and_1m(&b)
	run_glasswing_bus_64(&b)
	fmt.sbprintf(&b, "}}\n")

	err := os.write_entire_file(out_path, transmute([]u8)strings.to_string(b))
	if err != nil {
		fmt.eprintln("write failed")
		os.exit(1)
	}
}
