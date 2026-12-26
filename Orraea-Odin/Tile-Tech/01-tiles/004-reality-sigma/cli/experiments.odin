package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import rs "../src"

// ============================================================================
// REALITY-SIGMA-A001 · G5..G10 Experimental Suites (CLI Harness)
// Fresh prospectively sealed populations — NEVER reusing 50001..50256!
//   G5: Phase-locking torture atlas (255 drives, periods 2..64, 4 arms, 7 stimuli)
//   G6: 70001..70128 (adaptive {S, C} observation mechanism selection)
//   G7: 71001..71032 (representation plasticity beyond capacity + 10^6 horizon)
//   G8: 72001..72064 (localized historical interpretation 5-rung ladder)
//   G9: 73001..73064 (autonomous measurement expenditure frontier @ B=6,9,12)
//   G10: 74001..74064 (integration ladder Sigma_0..Sigma_4 subtraction-paradox attack)
// ============================================================================

// Native integer environment generator (mirrors experiment.py structure using xorshift32).
Env_Item :: struct {
	x:      u32,
	weak:   bool,
	label:  u8,
	flip:   bool,
	block:  u8,
	idx:    u16,
	trap:   bool,
}

env_shuffle_u8 :: proc "contextless" (rng: ^u32, a: []u8) {
	for i := len(a) - 1; i > 0; i -= 1 {
		j := int(rs.sigma_rng_next(rng) % u32(i + 1))
		a[i], a[j] = a[j], a[i]
	}
}

build_episode :: proc(seed: u32, scenario: string, buf: []Env_Item) -> int {
	g := seed
	codes: [12]u32
	for i in 0 ..< 12 {
		codes[i] = rs.sigma_rng_next(&g)
	}
	if scenario == "collision" || scenario == "partial" {
		for i in 0 ..< 4 { codes[4 + i] = codes[i] }
	}
	labels: [12]u8
	for grp in 0 ..< 3 {
		y := [4]u8{0, 0, 1, 1}
		env_shuffle_u8(&g, y[:])
		for i in 0 ..< 4 { labels[grp * 4 + i] = y[i] }
	}
	if scenario == "collision" || scenario == "partial" {
		for i in 0 ..< 4 { labels[4 + i] = 1 - labels[i] }
	}
	if scenario == "partial" {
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
			is_trap_scen := (scenario == "trap") || (scenario == "switch" && (j == 1 || j == 3 || j == 5))
			if is_trap_scen {
				e := rs.sigma_rng_next(&g) & rs.sigma_rng_next(&g) & rs.sigma_rng_next(&g) & rs.sigma_rng_next(&g)
				x ~= e
			}
			flip := (rs.sigma_rng_next(&g) % 10) == 0
			trap := is_trap_scen && ((rs.sigma_rng_next(&g) % 5) == 0)
			buf[pos] = Env_Item{x = x, weak = weak, label = labels[k], flip = flip, block = u8(j), idx = u16(i), trap = trap}
			pos += 1
		}
	}
	return pos
}

// ── G5 · Phase-Locking & Conserved Observation Torture Atlas ─────────────────

run_g5_phase :: proc(out_path: string) -> bool {
	b: strings.Builder
	strings.builder_init(&b)
	defer strings.builder_destroy(&b)

	// 1. Exact phase.c parity check: 255 drives x 65,536 ticks, modes 0 (det) and 1 (dither)
	phase_csv: strings.Builder
	strings.builder_init(&phase_csv)
	defer strings.builder_destroy(&phase_csv)

	cons_fails := 0
	worst_skew_bp: [2]int
	d128_k: [2]u32
	d128_even: [2]u32
	for mode in 0 ..< 2 {
		for p := u32(1); p < 256; p += 1 {
			rng := u32(1009 + p)
			r: u32 = 0
			k: u32 = 0
			even: u32 = 0
			peak: u32 = 0
			for t := u32(0); t < 65536; t += 1 {
				jit := (rs.sigma_rng_next(&rng) & 255) if mode == 1 else u32(0)
				bit := rs.sigma_pulse_q8(&r, p, jit)
				k += bit
				if (t & 1) == 0 { even += bit }
				if r > peak { peak = r }
				if !rs.sigma_verify_q8_conservation(u64(k), u64(t + 1) * u64(p), 0, r, mode == 1) {
					cons_fails += 1
				}
			}
			skew := abs(2 * int(even) - int(k)) * 10000 / max(int(k), 1)
			if skew > worst_skew_bp[mode] { worst_skew_bp[mode] = skew }
			if p == 128 {
				d128_k[mode] = k
				d128_even[mode] = even
			}
			fmt.sbprintf(&phase_csv, "%d,%d,%d,%d,%d,%d\n", mode, p, k, even, peak, r)
		}
	}
	csv_path := "C:/orraea-odin-target/reality-sigma/a001/g5-odin-phase.csv"
	_ = os.write_entire_file(csv_path, transmute([]u8)strings.to_string(phase_csv))

	// 2. Expanded torture across periods 2..64, 4 arms, and 4 excitation waveforms
	//    (constant, alternating, periodic, abrupt_switch) + correlated/sync population check!
	arms := [4]string{"det_carry", "stochastic", "dither_q8", "phase_offset"}
	waves := [4]string{"constant_128", "alternating_64_192", "periodic_ramp", "abrupt_switch"}

	fmt.sbprintf(&b, "{{\n  \"schema\": \"REALITY-SIGMA-A001-G5-PHASE-ATLAS-V01\",\n")
	fmt.sbprintf(&b, "  \"phase_c_parity\": {{\n")
	fmt.sbprintf(&b, "    \"conservation_failures\": %d,\n", cons_fails)
	fmt.sbprintf(&b, "    \"det_worst_parity_skew_bp\": %d, \"dither_worst_parity_skew_bp\": %d,\n", worst_skew_bp[0], worst_skew_bp[1])
	fmt.sbprintf(&b, "    \"det_p128_total\": %d, \"det_p128_even\": %d,\n", d128_k[0], d128_even[0])
	fmt.sbprintf(&b, "    \"dither_p128_total\": %d, \"dither_p128_even\": %d\n", d128_k[1], d128_even[1])
	fmt.sbprintf(&b, "  }},\n  \"torture_periods_2_64\": [\n")

	T_SIM :: 16384
	for ai in 0 ..< 4 {
		for wi in 0 ..< 4 {
			worst_conc_bp := 0
			worst_period := 0
			r: u32 = 128 if ai == 3 else 0
			rng: u32 = 0x5160_0001 + u32(ai * 31 + wi * 7)
			sum_p: u64 = 0
			spikes: u64 = 0
			r0 := r
			prev_bit: u32 = 0
			same_adj := 0
			// Track residue histogram for periods 2..64
			hists: [65][64]u32
			t0 := time.now()
			for t := 0; t < T_SIM; t += 1 {
				p: u32 = 128
				switch wi {
				case 0: p = 128
				case 1: p = 64 if (t & 1) == 0 else 192
				case 2: p = u32(16 + ((t * 17) % 224))
				case 3: p = 32 if t < 4096 else (224 if t < 8192 else (96 if t < 12288 else 160))
				}
				sum_p += u64(p)
				bit: u32 = 0
				switch ai {
				case 0: bit = rs.sigma_pulse_q8(&r, p, 0)
				case 1: bit = 1 if (rs.sigma_rng_next(&rng) & 255) < p else 0
				case 2: bit = rs.sigma_pulse_q8(&r, p, rs.sigma_rng_next(&rng) & 255)
				case 3: bit = rs.sigma_pulse_q8(&r, p, 0)
				}
				if t > 0 && bit == prev_bit { same_adj += 1 }
				prev_bit = bit
				if bit != 0 {
					spikes += 1
					for per := 2; per <= 64; per += 1 {
						hists[per][t % per] += 1
					}
				}
			}
			dt_ns := time.duration_seconds(time.diff(t0, time.now())) * 1e9 / f64(T_SIM)
			for per := 2; per <= 64; per += 1 {
				mx: u32 = 0
				mn: u32 = max(u32)
				for rem in 0 ..< per {
					if hists[per][rem] > mx { mx = hists[per][rem] }
					if hists[per][rem] < mn { mn = hists[per][rem] }
				}
				conc_bp := int(mx - mn) * per * 10000 / max(int(spikes), 1)
				if conc_bp > worst_conc_bp {
					worst_conc_bp = conc_bp
					worst_period = per
				}
			}
			cons_ok := true
			if ai != 1 {
				cons_ok = rs.sigma_verify_q8_conservation(spikes, sum_p, r0, r, ai == 2)
			}
			cons_err_q8 := abs(i64(spikes << 8) + i64(r) - i64(sum_p) - i64(r0))
			if ai == 1 {
				cons_err_q8 = abs(i64(spikes << 8) - i64(sum_p))
			}
			autocorr_bp := (2 * same_adj - (T_SIM - 1)) * 10000 / (T_SIM - 1)
			comma := "," if (ai * 4 + wi + 1 < 16) else ""
			fmt.sbprintf(&b, "    {{\"arm\":\"%s\",\"wave\":\"%s\",\"spikes\":%d,\"cons_ok\":%v,\"cons_err_q8\":%d,\"worst_conc_bp\":%d,\"worst_period\":%d,\"autocorr_bp\":%d,\"ns_per_pulse\":%.2f}}%s\n",
				arms[ai], waves[wi], spikes, cons_ok, cons_err_q8, worst_conc_bp, worst_period, autocorr_bp, dt_ns, comma)
		}
	}

	// 3. Synchronized population correlation (32 identical wires, p=128):
	//    det_same_init vs dither_shared_rng vs dither_indep_rng vs phase_offset_32
	sync_names := [4]string{"det_sync_init", "dither_shared_rng", "dither_indep_rng", "phase_offset_32"}
	fmt.sbprintf(&b, "  ],\n  \"wire_sync_32\": [\n")
	for si in 0 ..< 4 {
		res: [32]u32
		rngs: [32]u32
		for w in 0 ..< 32 {
			res[w] = rs.sigma_phase_offset_init(w) if si == 3 else 0
			rngs[w] = 0x7777_0001 + u32(w * 997)
		}
		shared_rng: u32 = 0x7777_0001
		full_sync_ticks := 0
		max_pop := 0
		min_pop := 32
		for _ in 0 ..< 4096 {
			pop := 0
			sj := rs.sigma_rng_next(&shared_rng) & 255
			for w in 0 ..< 32 {
				jit: u32 = 0
				if si == 1 { jit = sj }
				if si == 2 { jit = rs.sigma_rng_next(&rngs[w]) & 255 }
				pop += int(rs.sigma_pulse_q8(&res[w], 128, jit))
			}
			if pop == 0 || pop == 32 { full_sync_ticks += 1 }
			if pop > max_pop { max_pop = pop }
			if pop < min_pop { min_pop = pop }
		}
		comma := "," if si + 1 < 4 else ""
		fmt.sbprintf(&b, "    {{\"mode\":\"%s\",\"full_sync_ticks\":%d,\"min_pop\":%d,\"max_pop\":%d}}%s\n",
			sync_names[si], full_sync_ticks, min_pop, max_pop, comma)
	}
	fmt.sbprintf(&b, "  ],\n  \"status\": \"%s\"\n}}\n", "PASS" if cons_fails == 0 else "FAIL")
	err := os.write_entire_file(out_path, transmute([]u8)strings.to_string(b))
	return err == nil && cons_fails == 0
}

// ── G6 · Adaptive Observation Mechanism Selection (70001..70128) ─────────────

run_g6_selector :: proc(out_path: string) -> bool {
	b: strings.Builder
	strings.builder_init(&b)
	defer strings.builder_destroy(&b)

	modes := [6]rs.Obs_Select_Mode{.Fixed_Stochastic, .Fixed_Conserved, .Random_50_50, .Alternating, .Adaptive_Causal, .Oracle_Upper}
	mnames := [6]string{"fixed_stochastic", "fixed_conserved", "random_50_50", "alternating", "adaptive_causal", "oracle_upper"}
	scens := [3]string{"mixed", "trap", "switch"}
	buf := make([]Env_Item, 1600)
	defer delete(buf)

	fmt.sbprintf(&b, "{{\n  \"schema\": \"REALITY-SIGMA-A001-G6-SELECTOR-V01\",\n  \"seeds\": \"70001..70128\",\n  \"results\": [\n")
	for sc_i in 0 ..< 3 {
		for mi in 0 ..< 6 {
			tot_n: i64 = 0
			tot_hits: i64 = 0
			tot_clocks: i64 = 0
			tot_viols: i64 = 0
			tot_c_chosen: i64 = 0
			for s := u32(70001); s <= 70128; s += 1 {
				n := build_episode(s, scens[sc_i], buf)
				blk: rs.Sigma_Block
				rs.sigma_block_init(&blk, .Cap, .Wide, 8, s)
				sel: rs.Obs_Selector_State
				rs.obs_selector_init(&sel, 24)
				srng := s * 7919 + 17
				crng := s * 6151 + 29
				// Queue for causal delayed hit attribution
				q_pred: [9]u8
				q_y: [9]u8
				qh := 0; qt := 0; qlen := 0
				for t in 0 ..< n {
					it := buf[t]
					oracle_c := it.trap || (scens[sc_i] == "trap") || (scens[sc_i] == "switch" && (it.block & 1) == 1)
					use_c := rs.obs_selector_choose(&sel, modes[mi], &crng, oracle_c)
					if use_c { tot_c_chosen += 1 }
					blk.core.policy = u8(rs.Obs_Policy.Bounded) if use_c else u8(rs.Obs_Policy.Cap)
					noisy := it.label ~ (u8(1) if it.flip else u8(0))
					pred, _, exp_n, _ := rs.sigma_block_step_native(&blk, it.x, it.weak, it.trap, noisy, &srng, rs.sigma_rng_next(&crng), use_c)
					rs.obs_selector_record_obs(&sel, use_c, blk.core.last_disagreement)
					if pred == it.label { tot_hits += 1 }
					tot_n += 1
					tot_clocks += i64(exp_n)
					q_pred[qt] = pred; q_y[qt] = noisy; qt = (qt + 1) % 9; qlen += 1
					if qlen > 8 {
						corr := (q_pred[qh] == q_y[qh])
						rs.obs_selector_apply_feedback(&sel, corr, 0)
						qh = (qh + 1) % 9; qlen -= 1
					}
				}
				tot_viols += i64(blk.counters.budget_viols)
			}
			comma := "," if (sc_i * 6 + mi + 1 < 18) else ""
			fmt.sbprintf(&b, "    {{\"scenario\":\"%s\",\"selector\":\"%s\",\"total\":%d,\"hits\":%d,\"acc_bp\":%d,\"clocks_x1000\":%d,\"pct_conserved_bp\":%d,\"budget_viols\":%d}}%s\n",
				scens[sc_i], mnames[mi], tot_n, tot_hits, tot_hits * 10000 / tot_n, tot_clocks * 1000 / tot_n, tot_c_chosen * 10000 / tot_n, tot_viols, comma)
		}
	}
	fmt.sbprintf(&b, "  ]\n}}\n")
	err := os.write_entire_file(out_path, transmute([]u8)strings.to_string(b))
	return err == nil
}

// ── G7 · Representation Plasticity Beyond Physical Capacity (71001..71032) ─────

run_g7_capacity :: proc(out_path: string) -> bool {
	b: strings.Builder
	strings.builder_init(&b)
	defer strings.builder_destroy(&b)

	n_latents_arr := [6]int{8, 16, 32, 64, 128, 256}
	pols := [6]rs.Replace_Policy{.Freeze_Cap, .Random_Replace, .FIFO, .LRU, .LFU, .Evidence_Plastic}
	pnames := [6]string{"freeze_cap", "random", "fifo", "lru", "lfu", "evidence_plastic"}

	fmt.sbprintf(&b, "{{\n  \"schema\": \"REALITY-SIGMA-A001-G7-CAPACITY-V01\",\n  \"seeds\": \"71001..71032\",\n  \"saturation_sweep\": [\n")
	for li in 0 ..< 6 {
		nl := n_latents_arr[li]
		for pi in 0 ..< 6 {
			tot_n: i64 = 0
			tot_hits: i64 = 0
			tot_repl: i64 = 0
			tot_stale: i64 = 0
			tot_ret_hits: i64 = 0
			tot_ret_n: i64 = 0
			for s := u32(71001); s <= 71032; s += 1 {
				g := s
				codes: [256]u32
				labels: [256]u8
				for i in 0 ..< nl {
					codes[i] = rs.sigma_rng_next(&g)
					labels[i] = u8(i & 1)
				}
				blk: rs.Sigma_Block
				rs.sigma_block_init(&blk, .Cap, .Grow, 8, s, u64(s), true)
				meta: rs.Capacity_Meta
				srng := s * 1009 + 7
				// Recurring + disappearing + rotating windows (2048 steps per seed)
				for t in 0 ..< 2048 {
					k_idx := 0
					if t < 512 {
						k_idx = int(rs.sigma_rng_next(&g) % u32(min(nl, 16)))
					} else if t < 1536 {
						// Sweep through full latent population in active windows of 16
						base := ((t - 512) / 128) * 16 % max(nl, 1)
						k_idx = (base + int(rs.sigma_rng_next(&g) % u32(min(nl, 16)))) % nl
					} else {
						// Return to first min(nl, 16) representations (retention & recovery test!)
						k_idx = int(rs.sigma_rng_next(&g) % u32(min(nl, 16)))
					}
					x := codes[k_idx]
					weak := (rs.sigma_rng_next(&g) & 1) != 0
					z, n_exp, _, _ := rs.sigma_sense_step_native(x, weak, false, .Cap, blk.core.credit, &blk.core.residuals, &srng, rs.sigma_rng_next(&srng))
					_ = rs.sigma_charge_budget(.Cap, &blk.core.credit, n_exp, &blk.core.clocks_spent)
					slot, repl, _ := rs.sigma_cap_observe_bank(&blk.core, &meta, z, pols[pi], &srng, 10, &blk.counters)
					if repl { tot_repl += 1 }
					pred := rs.sigma_predict_slot(&blk.core, slot)
					if pred == labels[k_idx] {
						tot_hits += 1
						if t >= 1536 { tot_ret_hits += 1 }
					} else if meta.conflict_cnt[slot] < 255 {
						meta.conflict_cnt[slot] += 1
					}
					tot_n += 1
					if t >= 1536 { tot_ret_n += 1 }
					noisy := labels[k_idx] ~ (u8(1) if (rs.sigma_rng_next(&g) % 10) == 0 else u8(0))
					_ = rs.sigma_feedback_cycle(&blk.core, slot, noisy, .Grow, &blk.counters)
				}
				tot_stale += i64(blk.counters.stale_rejected)
			}
			comma := "," if (li * 6 + pi + 1 < 36) else ""
			fmt.sbprintf(&b, "    {{\"latents\":%d,\"policy\":\"%s\",\"acc_bp\":%d,\"return_bp\":%d,\"replacements\":%d,\"stale_rejected\":%d}}%s\n",
				nl, pnames[pi], tot_hits * 10000 / tot_n, tot_ret_hits * 10000 / max(tot_ret_n, 1), tot_repl, tot_stale, comma)
		}
	}

	// Extended horizon test: 10^3, 10^4, 10^5, 10^6 experiences (latents=64 vs cap=16, Evidence_Plastic vs Freeze_Cap)
	horizons := [4]int{1000, 10000, 100000, 1000000}
	fmt.sbprintf(&b, "  ],\n  \"horizons_64_vs_16\": [\n")
	for hi in 0 ..< 4 {
		H := horizons[hi]
		for pi in 0 ..< 2 {
			pol := rs.Replace_Policy.Freeze_Cap if pi == 0 else rs.Replace_Policy.Evidence_Plastic
			pname := "freeze_cap" if pi == 0 else "evidence_plastic"
			g: u32 = 71999
			codes: [64]u32
			labels: [64]u8
			for i in 0 ..< 64 { codes[i] = rs.sigma_rng_next(&g); labels[i] = u8(i & 1) }
			blk: rs.Sigma_Block
			rs.sigma_block_init(&blk, .Cap, .Grow, 8, 71999, 71999, true)
			meta: rs.Capacity_Meta
			srng: u32 = 71999 * 31
			hits: i64 = 0
			last_q_hits: i64 = 0
			last_q_n: i64 = 0
			t0 := time.now()
			for t in 0 ..< H {
				base := ((t / 256) * 8) & 63
				k_idx := (base + int(rs.sigma_rng_next(&g) & 15)) & 63
				weak := (rs.sigma_rng_next(&g) & 1) != 0
				z, n_exp, _, _ := rs.sigma_sense_step_native(codes[k_idx], weak, false, .Cap, blk.core.credit, &blk.core.residuals, &srng, rs.sigma_rng_next(&srng))
				_ = rs.sigma_charge_budget(.Cap, &blk.core.credit, n_exp, &blk.core.clocks_spent)
				slot, _, _ := rs.sigma_cap_observe_bank(&blk.core, &meta, z, pol, &srng, 10, &blk.counters)
				pred := rs.sigma_predict_slot(&blk.core, slot)
				if pred == labels[k_idx] {
					hits += 1
					if t >= (H * 3) / 4 { last_q_hits += 1 }
				}
				if t >= (H * 3) / 4 { last_q_n += 1 }
				noisy := labels[k_idx] ~ (u8(1) if (rs.sigma_rng_next(&g) % 10) == 0 else u8(0))
				_ = rs.sigma_feedback_cycle(&blk.core, slot, noisy, .Grow, &blk.counters)
			}
			el_ms := time.duration_seconds(time.diff(t0, time.now())) * 1000.0
			comma := "," if (hi * 2 + pi + 1 < 8) else ""
			fmt.sbprintf(&b, "    {{\"horizon\":%d,\"policy\":\"%s\",\"overall_bp\":%d,\"tail_q_bp\":%d,\"replacements\":%d,\"stale_rejected\":%d,\"budget_viols\":%d,\"elapsed_ms\":%.2f}}%s\n",
				H, pname, hits * 10000 / i64(H), last_q_hits * 10000 / max(last_q_n, 1), blk.counters.replacements, blk.counters.stale_rejected, blk.counters.budget_viols, el_ms, comma)
		}
	}
	fmt.sbprintf(&b, "  ]\n}}\n")
	err := os.write_entire_file(out_path, transmute([]u8)strings.to_string(b))
	return err == nil
}

// ── G8 · Localized Historical Interpretation 5-Rung Ladder (72001..72064) ────

run_g8_history :: proc(out_path: string) -> bool {
	b: strings.Builder
	strings.builder_init(&b)
	defer strings.builder_destroy(&b)

	hmodes := [5]rs.Hist_Mode{.Single_Destructive, .Global_Reversible, .Per_Slot_Reversible, .Multi_Assoc_K2, .Shared_Ctx_Localized}
	hnames := [5]string{"single_destructive", "global_reversible", "per_slot_reversible", "multi_assoc_k2", "shared_ctx_localized"}
	scens := [2]string{"collision", "partial"}
	buf := make([]Env_Item, 1600)
	defer delete(buf)

	fmt.sbprintf(&b, "{{\n  \"schema\": \"REALITY-SIGMA-A001-G8-HISTORY-V01\",\n  \"seeds\": \"72001..72064\",\n  \"hist_bank_bytes\": %d,\n  \"results\": [\n", size_of(rs.History_Bank))
	for sc_i in 0 ..< 2 {
		for hi in 0 ..< 5 {
			tot_n: i64 = 0; tot_hits: i64 = 0
			r8: i64 = 0; r16: i64 = 0; r32: i64 = 0; r64: i64 = 0
			c_new: i64 = 0
			unchanged_hits: i64 = 0; unchanged_n: i64 = 0
			tot_sw: i64 = 0
			for s := u32(72001); s <= 72064; s += 1 {
				n := build_episode(s, scens[sc_i], buf)
				blk: rs.Sigma_Block
				rs.sigma_block_init(&blk, .Cap, .Wide, 8, s)
				hb: rs.History_Bank
				rs.hist_init(&hb, hmodes[hi])
				srng := s * 4099 + 11
				q_slot: [9]u8
				q_y: [9]u8
				qh := 0; qt := 0; qlen := 0
				for t in 0 ..< n {
					it := buf[t]
					z, exp_n, _, _ := rs.sigma_sense_step_native(it.x, it.weak, false, .Cap, blk.core.credit, &blk.core.residuals, &srng, rs.sigma_rng_next(&srng))
					_ = rs.sigma_charge_budget(.Cap, &blk.core.credit, exp_n, &blk.core.clocks_spent)
					slot, _ := rs.sigma_bank_observe(&blk.core, z, .Wide, &blk.counters)
					pred := rs.hist_predict(&hb, &blk.core, slot)
					hit := i64(1) if pred == it.label else i64(0)
					tot_hits += hit
					tot_n += 1
					if it.block == 2 {
						if it.idx < 8  { r8  += hit }
						if it.idx < 16 { r16 += hit }
						if it.idx < 32 { r32 += hit }
						if it.idx < 64 { r64 += hit }
					}
					if it.block == 3 && it.idx < 32 { c_new += hit }
					if scens[sc_i] == "partial" && it.block == 1 {
						// Unchanged associations in block 1 share labels with block 0!
						// Track post-switch stability approximation across entire block 1
						unchanged_hits += hit
						unchanged_n += 1
					}
					noisy := it.label ~ (u8(1) if it.flip else u8(0))
					q_slot[qt] = slot; q_y[qt] = noisy; qt = (qt + 1) % 9; qlen += 1
					if qlen > 8 {
						_ = rs.hist_teach(&hb, &blk.core, q_slot[qh], q_y[qh])
						qh = (qh + 1) % 9; qlen -= 1
					}
				}
				tot_sw += i64(hb.switches)
			}
			n_s := i64(64)
			comma := "," if (sc_i * 5 + hi + 1 < 10) else ""
			fmt.sbprintf(&b, "    {{\"scenario\":\"%s\",\"hist_mode\":\"%s\",\"acc_bp\":%d,\"ret8_bp\":%d,\"ret16_bp\":%d,\"ret32_bp\":%d,\"ret64_bp\":%d,\"new32_bp\":%d,\"blk1_bp\":%d,\"switches\":%d}}%s\n",
				scens[sc_i], hnames[hi], tot_hits * 10000 / tot_n,
				r8 * 10000 / (8 * n_s), r16 * 10000 / (16 * n_s), r32 * 10000 / (32 * n_s), r64 * 10000 / (64 * n_s),
				c_new * 10000 / (32 * n_s),
				(unchanged_hits * 10000 / max(unchanged_n, 1)) if unchanged_n > 0 else 0,
				tot_sw, comma)
		}
	}
	fmt.sbprintf(&b, "  ]\n}}\n")
	err := os.write_entire_file(out_path, transmute([]u8)strings.to_string(b))
	return err == nil
}

// ── G9 · Autonomous Measurement Expenditure Frontier (73001..73064) ──────────

run_g9_budget :: proc(out_path: string) -> bool {
	b: strings.Builder
	strings.builder_init(&b)
	defer strings.builder_destroy(&b)

	budgets := [3]i32{6, 9, 12}
	pnames := [4]string{"fixed_2", "engineered_tau7", "learned_utility", "oracle_weak"}
	buf := make([]Env_Item, 1600)
	defer delete(buf)

	fmt.sbprintf(&b, "{{\n  \"schema\": \"REALITY-SIGMA-A001-G9-BUDGET-V01\",\n  \"seeds\": \"73001..73064\",\n  \"frontier\": [\n")
	for bi in 0 ..< 3 {
		bps := budgets[bi]
		for pi in 0 ..< 4 {
			tot_n: i64 = 0; tot_hits: i64 = 0; tot_clocks: i64 = 0; viols: i64 = 0
			for s := u32(73001); s <= 73064; s += 1 {
				n := build_episode(s, "mixed", buf)
				blk: rs.Sigma_Block
				rs.sigma_block_init(&blk, .Cap, .Wide, 8, s)
				bl: rs.Budget_Learner
				// Reward alpha scales naturally with budget tightness (tighter budget = higher clock penalty!)
				beta := i32(2) if bps == 6 else i32(1)
				rs.budget_learner_init(&bl, bps, 24, beta)
				srng := s * 8191 + 5
				q_p: [9]u8; q_y: [9]u8
				qh := 0; qt := 0; qlen := 0
				for t in 0 ..< n {
					it := buf[t]
					// Pilot 2 clocks (always paid!)
					p0 := rs.sigma_sense_stochastic_xorshift(it.x, it.weak, &srng)
					p1 := rs.sigma_sense_stochastic_xorshift(it.x, it.weak, &srng)
					d := rs.sigma_disagreement(p0, p1)
					exp_n: u8 = 2
					switch pi {
					case 0: exp_n = 2
					case 1: exp_n = rs.budget_learner_choose(&bl, d, false)
					case 2: exp_n = rs.budget_learner_choose(&bl, d, true)
					case 3:
						cost_ext := i32(16) - bps
						exp_n = 16 if (it.weak && bl.credit >= cost_ext) else 2
					}
					rs.budget_learner_record(&bl, d, exp_n)
					if bl.credit < 0 { viols += 1 }
					pulses: [16]u32
					pulses[0] = p0; pulses[1] = p1
					for k := 2; k < int(exp_n); k += 1 {
						pulses[k] = rs.sigma_sense_stochastic_xorshift(it.x, it.weak, &srng)
					}
					z := p0 if exp_n == 2 else rs.sigma_majority_integrate(pulses[:], int(exp_n))
					slot, _ := rs.sigma_bank_observe(&blk.core, z, .Wide, &blk.counters)
					pred := rs.sigma_predict_slot(&blk.core, slot)
					if pred == it.label { tot_hits += 1 }
					tot_n += 1
					tot_clocks += i64(exp_n)
					noisy := it.label ~ (u8(1) if it.flip else u8(0))
					_ = rs.sigma_feedback_cycle(&blk.core, slot, noisy, .Wide, &blk.counters)
					q_p[qt] = pred; q_y[qt] = noisy; qt = (qt + 1) % 9; qlen += 1
					if qlen > 8 {
						rs.budget_learner_feedback(&bl, q_p[qh] == q_y[qh], 0)
						qh = (qh + 1) % 9; qlen -= 1
					}
				}
			}
			comma := "," if (bi * 4 + pi + 1 < 12) else ""
			fmt.sbprintf(&b, "    {{\"budget\":%d,\"policy\":\"%s\",\"acc_bp\":%d,\"clocks_x1000\":%d,\"budget_viols\":%d}}%s\n",
				bps, pnames[pi], tot_hits * 10000 / tot_n, tot_clocks * 1000 / tot_n, viols, comma)
		}
	}
	fmt.sbprintf(&b, "  ]\n}}\n")
	err := os.write_entire_file(out_path, transmute([]u8)strings.to_string(b))
	return err == nil
}

// ── G10 · Integration Ladder Sigma_0..Sigma_4 Subtraction-Paradox Attack ─────

run_g10_integration :: proc(out_path: string) -> bool {
	b: strings.Builder
	strings.builder_init(&b)
	defer strings.builder_destroy(&b)

	// Sigma_0: Native reference (Cap, Wide, Single_Destructive, Freeze_Cap, tau=7)
	// Sigma_1: + G6 Adaptive_Causal {S, C} selector
	// Sigma_2: + G7 Evidence_Plastic replacement
	// Sigma_3: + G8 Per_Slot_Reversible localized history
	// Sigma_4: + G9 Learned_Utility expenditure
	rungs := [5]string{"sigma_0_ref", "sigma_1_obs", "sigma_2_rep", "sigma_3_hist", "sigma_4_full"}
	scens := [4]string{"mixed", "trap", "collision", "partial"}
	buf := make([]Env_Item, 1600)
	defer delete(buf)

	fmt.sbprintf(&b, "{{\n  \"schema\": \"REALITY-SIGMA-A001-G10-INTEGRATION-V01\",\n  \"seeds\": \"74001..74064\",\n  \"ladder\": [\n")
	for sc_i in 0 ..< 4 {
		for ri in 0 ..< 5 {
			use_obs  := ri >= 1
			use_rep  := ri >= 2
			use_hist := ri >= 3
			use_budg := ri >= 4
			tot_n: i64 = 0; tot_hits: i64 = 0; tot_clocks: i64 = 0; r32: i64 = 0
			for s := u32(74001); s <= 74064; s += 1 {
				n := build_episode(s, scens[sc_i], buf)
				blk: rs.Sigma_Block
				rs.sigma_block_init(&blk, .Cap, .Wide, 8, s)
				sel: rs.Obs_Selector_State
				rs.obs_selector_init(&sel, 24)
				meta: rs.Capacity_Meta
				hb: rs.History_Bank
				rs.hist_init(&hb, .Per_Slot_Reversible if use_hist else .Single_Destructive)
				bl: rs.Budget_Learner
				rs.budget_learner_init(&bl, 9, 24, 1)
				srng := s * 5003 + 13
				crng := s * 6007 + 19
				q_slot: [9]u8; q_p: [9]u8; q_y: [9]u8
				qh := 0; qt := 0; qlen := 0
				for t in 0 ..< n {
					it := buf[t]
					use_c := rs.obs_selector_choose(&sel, .Adaptive_Causal if use_obs else .Fixed_Stochastic, &crng, false)
					pw := it.weak != it.trap
					p0, p1: u32
					if use_c {
						p0 = rs.sigma_sense_dither_mod32(it.x, pw, &blk.core.residuals, &blk.core.dither_rng)
						p1 = rs.sigma_sense_dither_mod32(it.x, pw, &blk.core.residuals, &blk.core.dither_rng)
					} else {
						p0 = rs.sigma_sense_stochastic_xorshift(it.x, pw, &srng)
						p1 = rs.sigma_sense_stochastic_xorshift(it.x, pw, &srng)
					}
					d := rs.sigma_disagreement(p0, p1)
					exp_n := rs.budget_learner_choose(&bl, d, use_budg)
					rs.budget_learner_record(&bl, d, exp_n)
					pulses: [16]u32
					pulses[0] = p0; pulses[1] = p1
					for k := 2; k < int(exp_n); k += 1 {
						pulses[k] = rs.sigma_sense_dither_mod32(it.x, it.weak, &blk.core.residuals, &blk.core.dither_rng) if use_c else rs.sigma_sense_stochastic_xorshift(it.x, it.weak, &srng)
					}
					z := p0 if exp_n == 2 else rs.sigma_majority_integrate(pulses[:], int(exp_n))
					slot: u8
					if use_rep {
						slot, _, _ = rs.sigma_cap_observe_bank(&blk.core, &meta, z, .Evidence_Plastic, &srng, 12, &blk.counters)
					} else {
						slot, _ = rs.sigma_bank_observe(&blk.core, z, .Wide, &blk.counters)
					}
					pred := rs.hist_predict(&hb, &blk.core, slot)
					hit := i64(1) if pred == it.label else i64(0)
					tot_hits += hit; tot_n += 1; tot_clocks += i64(exp_n)
					if it.block == 2 && it.idx < 32 { r32 += hit }
					noisy := it.label ~ (u8(1) if it.flip else u8(0))
					rs.obs_selector_record_obs(&sel, use_c, u8(d))
					q_slot[qt] = slot; q_p[qt] = pred; q_y[qt] = noisy; qt = (qt + 1) % 9; qlen += 1
					if qlen > 8 {
						_ = rs.hist_teach(&hb, &blk.core, q_slot[qh], q_y[qh])
						corr := (q_p[qh] == q_y[qh])
						rs.obs_selector_apply_feedback(&sel, corr, 0)
						rs.budget_learner_feedback(&bl, corr, 0)
						qh = (qh + 1) % 9; qlen -= 1
					}
				}
			}
			comma := "," if (sc_i * 5 + ri + 1 < 20) else ""
			fmt.sbprintf(&b, "    {{\"scenario\":\"%s\",\"rung\":\"%s\",\"acc_bp\":%d,\"ret32_bp\":%d,\"clocks_x1000\":%d}}%s\n",
				scens[sc_i], rungs[ri], tot_hits * 10000 / tot_n, r32 * 10000 / (32 * 64), tot_clocks * 1000 / tot_n, comma)
		}
	}
	fmt.sbprintf(&b, "  ]\n}}\n")
	err := os.write_entire_file(out_path, transmute([]u8)strings.to_string(b))
	return err == nil
}
