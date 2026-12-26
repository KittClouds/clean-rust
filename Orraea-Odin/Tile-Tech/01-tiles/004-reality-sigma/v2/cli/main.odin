package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import rs "../../src"
import v2 ".."

// ============================================================================
// REALITY-SIGMA-V2 Â· Beyond-Scope Full Experimental Runner
// Uses FRESH sealed populations (80001..80064 / 81001..81032 / 82001..82064)
// â€” NEVER touching 50001..50256 or 70001..74064!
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

main :: proc() {
	out_path := os.args[1] if len(os.args) >= 2 else "C:/orraea-odin-target/reality-sigma/a001/v2/REALITY-SIGMA-V2-RESULTS.json"
	b: strings.Builder
	strings.builder_init(&b)
	defer strings.builder_destroy(&b)
	buf := make([]Env_Item, 1600)
	defer delete(buf)

	fmt.sbprintf(&b, "{{\n  \"schema\": \"REALITY-SIGMA-V2-RESULTS-V01\",\n")

	// â”€â”€ V2-I: Prime-Stride True-Carry Causal Selector (80001..80128) â”€â”€
	scens_i := [3]string{"mixed", "trap", "switch"}
	mnames_i := [4]string{"fixed_stochastic", "fixed_prime_carry", "v2_adaptive_causal", "oracle_upper"}
	fmt.sbprintf(&b, "  \"v2_obs_selector\": [\n")
	for sc_i in 0 ..< 3 {
		for mi in 0 ..< 4 {
			tot_n: i64 = 0; tot_h: i64 = 0; tot_c: i64 = 0; tot_pc: i64 = 0; viols: i64 = 0
			for s := u32(80001); s <= 80128; s += 1 {
				n := build_ep(s, scens_i[sc_i], buf)
				blk: rs.Sigma_Block
				rs.sigma_block_init(&blk, .Cap, .Wide, 8, s)
				v2.v2_init_prime_stride_res(&blk.core.residuals)
				sel: v2.V2_Obs_Selector
				v2.v2_sel_init(&sel)
				srng := s * 7919 + 3
				crng := s * 6151 + 11
				q_p: [9]u8; q_y: [9]u8; qh := 0; qt := 0; qlen := 0
				for t in 0 ..< n {
					it := buf[t]
					oracle_c := (scens_i[sc_i] == "trap") || (scens_i[sc_i] == "switch" && (it.block & 1) == 1)
					use_c := false
					switch mi {
					case 0: use_c = v2.v2_sel_choose(&sel, 0)
					case 1: use_c = v2.v2_sel_choose(&sel, 1)
					case 2: use_c = v2.v2_sel_choose(&sel, -1)
					case 3: use_c = oracle_c
					}
					if use_c { tot_pc += 1 }
					blk.core.policy = u8(rs.Obs_Policy.Bounded) if use_c else u8(rs.Obs_Policy.Cap)
					noisy := it.label ~ (u8(1) if it.flip else u8(0))
					pred, _, exp_n, _ := rs.sigma_block_step_native(&blk, it.x, it.weak, it.trap, noisy, &srng, rs.sigma_rng_next(&crng), false)
					v2.v2_sel_record(&sel, use_c, blk.core.last_disagreement)
					if pred == it.label { tot_h += 1 }
					tot_n += 1; tot_c += i64(exp_n)
					q_p[qt] = pred; q_y[qt] = noisy; qt = (qt + 1) % 9; qlen += 1
					if qlen > 8 {
						v2.v2_sel_feedback(&sel, q_p[qh] == q_y[qh], 0)
						qh = (qh + 1) % 9; qlen -= 1
					}
				}
				viols += i64(blk.counters.budget_viols)
			}
			comma := "," if (sc_i * 4 + mi + 1 < 12) else ""
			fmt.sbprintf(&b, "    {{\"scenario\":\"%s\",\"selector\":\"%s\",\"acc_bp\":%d,\"clocks_x1000\":%d,\"pct_carry_bp\":%d,\"budget_viols\":%d}}%s\n",
				scens_i[sc_i], mnames_i[mi], tot_h * 10000 / tot_n, tot_c * 1000 / tot_n, tot_pc * 10000 / tot_n, viols, comma)
		}
	}

	// â”€â”€ V2-II: In-Flight-Shielded Dual-Timescale Capacity (81001..81032 + 10^6!) â”€â”€
	fmt.sbprintf(&b, "  ],\n  \"v2_dual_capacity\": [\n")
	latents := [4]int{16, 32, 64, 256}
	for li in 0 ..< 4 {
		nl := latents[li]
		for pi in 0 ..< 2 {
			is_v2 := (pi == 1)
			pname := "v2_dual_shielded" if is_v2 else "baseline_lru"
			tot_n: i64 = 0; tot_h: i64 = 0; tot_ret_h: i64 = 0; tot_ret_n: i64 = 0; tot_repl: i64 = 0; tot_stale: i64 = 0
			for s := u32(81001); s <= 81032; s += 1 {
				g := s
				codes: [256]u32; labels: [256]u8
				for i in 0 ..< nl { codes[i] = rs.sigma_rng_next(&g); labels[i] = u8(i & 1) }
				blk: rs.Sigma_Block
				rs.sigma_block_init(&blk, .Cap, .Grow, 8, s, u64(s), true)
				dmeta: v2.V2_Dual_Meta
				lmeta: rs.Capacity_Meta
				srng := s * 1009 + 7
				q_s: [9]u8; qh := 0; qt := 0; qlen := 0
				for t in 0 ..< 2048 {
					k_idx := 0
					if t < 512 || t >= 1536 {
						k_idx = int(rs.sigma_rng_next(&g) % u32(min(nl, 16)))
					} else {
						base := ((t - 512) / 128) * 16 % max(nl, 1)
						k_idx = (base + int(rs.sigma_rng_next(&g) % u32(min(nl, 16)))) % nl
					}
					weak := (rs.sigma_rng_next(&g) & 1) != 0
					z, exp_n, _, _ := rs.sigma_sense_step_native(codes[k_idx], weak, false, .Cap, blk.core.credit, &blk.core.residuals, &srng, rs.sigma_rng_next(&srng))
					_ = rs.sigma_charge_budget(.Cap, &blk.core.credit, exp_n, &blk.core.clocks_spent)
					slot: u8; repl: bool
					if is_v2 {
						slot, repl, _ = v2.v2_dual_observe(&blk.core, &dmeta, z, 10, &blk.counters)
					} else {
						slot, repl, _ = rs.sigma_cap_observe_bank(&blk.core, &lmeta, z, .LRU, &srng, 10, &blk.counters)
					}
					if repl { tot_repl += 1 }
					pred := rs.sigma_predict_slot(&blk.core, slot)
					if pred == labels[k_idx] {
						tot_h += 1
						if t >= 1536 { tot_ret_h += 1 }
					}
					tot_n += 1
					if t >= 1536 { tot_ret_n += 1 }
					noisy := labels[k_idx] ~ (u8(1) if (rs.sigma_rng_next(&g) % 10) == 0 else u8(0))
					_ = rs.sigma_feedback_cycle(&blk.core, slot, noisy, .Grow, &blk.counters)
					q_s[qt] = slot; qt = (qt + 1) % 9; qlen += 1
					if qlen > 8 {
						if is_v2 { v2.v2_dual_release_pin(&dmeta, q_s[qh]) }
						qh = (qh + 1) % 9; qlen -= 1
					}
				}
				tot_stale += i64(blk.counters.stale_rejected)
			}
			comma := "," if (li * 2 + pi + 1 < 8) else ""
			fmt.sbprintf(&b, "    {{\"latents\":%d,\"policy\":\"%s\",\"acc_bp\":%d,\"return_bp\":%d,\"replacements\":%d,\"stale_rejected\":%d}}%s\n",
				nl, pname, tot_h * 10000 / tot_n, tot_ret_h * 10000 / max(tot_ret_n, 1), tot_repl, tot_stale, comma)
		}
	}

	// 10^6 horizon check for V2 Dual-Shielded!
	{
		H := 1000000
		g: u32 = 81999
		codes: [64]u32; labels: [64]u8
		for i in 0 ..< 64 { codes[i] = rs.sigma_rng_next(&g); labels[i] = u8(i & 1) }
		blk: rs.Sigma_Block
		rs.sigma_block_init(&blk, .Cap, .Grow, 8, 81999, 81999, true)
		dmeta: v2.V2_Dual_Meta
		srng: u32 = 81999 * 31
		q_s: [9]u8; qh := 0; qt := 0; qlen := 0
		hits: i64 = 0; tq_h: i64 = 0; tq_n: i64 = 0
		t0 := time.now()
		for t in 0 ..< H {
			base := ((t / 256) * 8) & 63
			k_idx := (base + int(rs.sigma_rng_next(&g) & 15)) & 63
			weak := (rs.sigma_rng_next(&g) & 1) != 0
			z, exp_n, _, _ := rs.sigma_sense_step_native(codes[k_idx], weak, false, .Cap, blk.core.credit, &blk.core.residuals, &srng, rs.sigma_rng_next(&srng))
			_ = rs.sigma_charge_budget(.Cap, &blk.core.credit, exp_n, &blk.core.clocks_spent)
			slot, _, _ := v2.v2_dual_observe(&blk.core, &dmeta, z, 10, &blk.counters)
			if rs.sigma_predict_slot(&blk.core, slot) == labels[k_idx] {
				hits += 1
				if t >= 750000 { tq_h += 1 }
			}
			if t >= 750000 { tq_n += 1 }
			noisy := labels[k_idx] ~ (u8(1) if (rs.sigma_rng_next(&g) % 10) == 0 else u8(0))
			_ = rs.sigma_feedback_cycle(&blk.core, slot, noisy, .Grow, &blk.counters)
			q_s[qt] = slot; qt = (qt + 1) % 9; qlen += 1
			if qlen > 8 { v2.v2_dual_release_pin(&dmeta, q_s[qh]); qh = (qh + 1) % 9; qlen -= 1 }
		}
		el_ms := time.duration_seconds(time.diff(t0, time.now())) * 1000.0
		fmt.sbprintf(&b, "  ],\n  \"v2_horizon_1m\": {{\"overall_bp\":%d,\"tail_q_bp\":%d,\"replacements\":%d,\"stale_rejected\":%d,\"pins_blocked\":%d,\"elapsed_ms\":%.2f}},\n",
			hits * 10000 / i64(H), tq_h * 10000 / tq_n, blk.counters.replacements, blk.counters.stale_rejected, dmeta.pins_blocked, el_ms)
	}

	// â”€â”€ V2-III: Autonomous Dual-Lagrangian VOI Learner (82001..82064) â”€â”€â”€â”€â”€â”€â”€â”€
	budgets := [3]i32{6, 9, 12}
	fmt.sbprintf(&b, "  \"v2_voi_frontier\": [\n")
	for bi in 0 ..< 3 {
		bps := budgets[bi]
		for pi in 0 ..< 3 {
			pname := "engineered_tau7" if pi == 0 else ("v2_dual_voi" if pi == 1 else "oracle_weak")
			tot_n: i64 = 0; tot_h: i64 = 0; tot_c: i64 = 0; viols: i64 = 0; sum_tau: i64 = 0
			for s := u32(82001); s <= 82064; s += 1 {
				n := build_ep(s, "mixed", buf)
				blk: rs.Sigma_Block
				rs.sigma_block_init(&blk, .Cap, .Wide, 8, s)
				vl: v2.V2_VOI_Learner
				v2.v2_voi_init(&vl, bps, s)
				srng := s * 8191 + 9
				q_p: [9]u8; q_y: [9]u8; qh := 0; qt := 0; qlen := 0
				for t in 0 ..< n {
					it := buf[t]
					p0 := rs.sigma_sense_stochastic_xorshift(it.x, it.weak, &srng)
					p1 := rs.sigma_sense_stochastic_xorshift(it.x, it.weak, &srng)
					d := rs.sigma_disagreement(p0, p1)
					cost_ext := i32(16) - bps
					exp_n: u8 = 2
					if pi == 0 {
						exp_n = 16 if (d > 7 && vl.credit >= cost_ext) else 2
					} else if pi == 1 {
						exp_n = v2.v2_voi_choose(&vl, d)
					} else {
						exp_n = 16 if (it.weak && vl.credit >= cost_ext) else 2
					}
					v2.v2_voi_record(&vl, d, exp_n)
					if vl.credit < 0 { viols += 1 }
					pulses: [16]u32; pulses[0] = p0; pulses[1] = p1
					for k := 2; k < int(exp_n); k += 1 {
						pulses[k] = rs.sigma_sense_stochastic_xorshift(it.x, it.weak, &srng)
					}
					z := p0 if exp_n == 2 else rs.sigma_majority_integrate(pulses[:], int(exp_n))
					slot, _ := rs.sigma_bank_observe(&blk.core, z, .Wide, &blk.counters)
					pred := rs.sigma_predict_slot(&blk.core, slot)
					if pred == it.label { tot_h += 1 }
					tot_n += 1; tot_c += i64(exp_n)
					noisy := it.label ~ (u8(1) if it.flip else u8(0))
					_ = rs.sigma_feedback_cycle(&blk.core, slot, noisy, .Wide, &blk.counters)
					q_p[qt] = pred; q_y[qt] = noisy; qt = (qt + 1) % 9; qlen += 1
					if qlen > 8 {
						if pi == 1 { v2.v2_voi_feedback(&vl, q_p[qh] == q_y[qh], 0) }
						qh = (qh + 1) % 9; qlen -= 1
					}
				}
				sum_tau += i64(vl.tau_q4)
			}
			comma := "," if (bi * 3 + pi + 1 < 9) else ""
			fmt.sbprintf(&b, "    {{\"budget\":%d,\"policy\":\"%s\",\"acc_bp\":%d,\"clocks_x1000\":%d,\"final_tau_x16\":%d,\"budget_viols\":%d}}%s\n",
				bps, pname, tot_h * 10000 / tot_n, tot_c * 1000 / tot_n, sum_tau / 64, viols, comma)
		}
	}

	// â”€â”€ V2-IV: Unified Zero-Subtraction-Paradox Organism (83001..83064) â”€â”€â”€â”€â”€â”€
	scens_u := [5]string{"mixed", "trap", "switch", "collision", "partial"}
	fmt.sbprintf(&b, "  ],\n  \"v2_unified_organism\": [\n")
	for sc_i in 0 ..< 5 {
		for arm in 0 ..< 2 {
			is_v2 := (arm == 1)
			aname := "v2_unified" if is_v2 else "sigma_0_ref"
			tot_n: i64 = 0; tot_h: i64 = 0; tot_c: i64 = 0; r32: i64 = 0; viols: i64 = 0
			for s := u32(83001); s <= 83064; s += 1 {
				n := build_ep(s, scens_u[sc_i], buf)
				blk: rs.Sigma_Block
				rs.sigma_block_init(&blk, .Cap, .Wide, 8, s)
				v2.v2_init_prime_stride_res(&blk.core.residuals)
				sel: v2.V2_Obs_Selector; v2.v2_sel_init(&sel)
				dmeta: v2.V2_Dual_Meta
				hb: rs.History_Bank; rs.hist_init(&hb, .Shared_Ctx_Localized if is_v2 else .Single_Destructive)
				vl: v2.V2_VOI_Learner; v2.v2_voi_init(&vl, 9, s)
				srng := s * 5003 + 13
				q_s: [9]u8; q_p: [9]u8; q_y: [9]u8; qh := 0; qt := 0; qlen := 0
				for t in 0 ..< n {
					it := buf[t]
					use_c := v2.v2_sel_choose(&sel, -1 if is_v2 else 0)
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
					exp_n: u8
					if is_v2 {
						exp_n = v2.v2_voi_choose(&vl, d)
					} else {
						exp_n = 16 if (d > 7 && vl.credit >= 7) else 2
					}
					v2.v2_voi_record(&vl, d, exp_n)
					if vl.credit < 0 { viols += 1 }
					pulses: [16]u32; pulses[0] = p0; pulses[1] = p1
					for k := 2; k < int(exp_n); k += 1 {
						pulses[k] = rs.sigma_sense_carry_mod32(it.x, it.weak, &blk.core.residuals) if use_c else rs.sigma_sense_stochastic_xorshift(it.x, it.weak, &srng)
					}
					z := p0 if exp_n == 2 else rs.sigma_majority_integrate(pulses[:], int(exp_n))
					slot: u8
					if is_v2 {
						slot, _, _ = v2.v2_dual_observe(&blk.core, &dmeta, z, 12, &blk.counters)
					} else {
						slot, _ = rs.sigma_bank_observe(&blk.core, z, .Wide, &blk.counters)
					}
					pred := rs.hist_predict(&hb, &blk.core, slot)
					hit := i64(1) if pred == it.label else i64(0)
					tot_h += hit; tot_n += 1; tot_c += i64(exp_n)
					if it.block == 2 && it.idx < 32 { r32 += hit }
					noisy := it.label ~ (u8(1) if it.flip else u8(0))
					v2.v2_sel_record(&sel, use_c, u8(d))
					q_s[qt] = slot; q_p[qt] = pred; q_y[qt] = noisy; qt = (qt + 1) % 9; qlen += 1
					if qlen > 8 {
						_ = rs.hist_teach(&hb, &blk.core, q_s[qh], q_y[qh])
						corr := (q_p[qh] == q_y[qh])
						if is_v2 {
							v2.v2_dual_release_pin(&dmeta, q_s[qh])
							v2.v2_sel_feedback(&sel, corr, 0)
							v2.v2_voi_feedback(&vl, corr, 0)
						}
						qh = (qh + 1) % 9; qlen -= 1
					}
				}
			}
			comma := "," if (sc_i * 2 + arm + 1 < 10) else ""
			fmt.sbprintf(&b, "    {{\"scenario\":\"%s\",\"arm\":\"%s\",\"acc_bp\":%d,\"ret32_bp\":%d,\"clocks_x1000\":%d,\"budget_viols\":%d}}%s\n",
				scens_u[sc_i], aname, tot_h * 10000 / tot_n, r32 * 10000 / (32 * 64), tot_c * 1000 / tot_n, viols, comma)
		}
	}

	fmt.sbprintf(&b, "  ]\n}}\n")
	err := os.write_entire_file(out_path, transmute([]u8)strings.to_string(b))
	if err != nil {
		fmt.eprintln("write failed")
		os.exit(1)
	}
}
