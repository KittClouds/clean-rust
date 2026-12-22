package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:thread"
import "core:time"
import rs "../src"

// ============================================================================
// REALITY-SIGMA-A001 · Standalone CLI, G3 Parity & G4 Scaling Runner
// Organism path is 100% zero-float integer Odin; reporting prints bp / ns.
// ============================================================================

parse_policy :: proc(s: string) -> rs.Obs_Policy {
	switch s {
	case "auto":    return .Auto
	case "2":       return .Fixed_2
	case "9":       return .Fixed_9
	case "16":      return .Fixed_16
	case "random":  return .Random
	case "oracle":  return .Oracle
	case "cap":     return .Cap
	case "carry":   return .Carry
	case "bounded": return .Bounded
	}
	return .Fixed_9
}

parse_mode :: proc(s: string) -> rs.Bank_Mode {
	switch s {
	case "grow":   return .Grow
	case "wide":   return .Wide
	case "static": return .Static
	case "freeze": return .Freeze
	case "mirror": return .Mirror
	}
	return .Grow
}

run_g3_parity :: proc(golden_dir: string, out_path: string) -> bool {
	files := [12]string{
		"trace_14001_mixed_cap_d8_wide.txt",
		"trace_14002_trap_bounded_d8_wide.txt",
		"trace_14003_collision_cap_d8_mirror.txt",
		"trace_14004_partial_bounded_d8_mirror.txt",
		"trace_14005_mixed_9_d8_grow.txt",
		"trace_14006_mixed_auto_d32_grow.txt",
		"trace_14007_mixed_auto_d8_static.txt",
		"trace_14008_mixed_auto_d8_freeze.txt",
		"trace_14009_mixed_random_d8_grow.txt",
		"trace_14010_mixed_oracle_d8_grow.txt",
		"trace_14011_mixed_16_d0_wide.txt",
		"trace_14012_mixed_2_d8_wide.txt",
	}

	b: strings.Builder
	strings.builder_init(&b)
	defer strings.builder_destroy(&b)
	fmt.sbprintf(&b, "{{\n  \"schema\": \"REALITY-SIGMA-A001-G3-PARITY-V01\",\n  \"cases\": [\n")

	total_steps := 0
	total_mismatches := 0
	res_mismatches := 0

	for fname, fi in files {
		full := fmt.tprintf("%s/%s", golden_dir, fname)
		raw, err := os.read_entire_file(full, context.allocator)
		if err != nil {
			fmt.eprintln("Failed to read golden trace:", full)
			return false
		}
		defer delete(raw)
		lines := strings.split_lines(string(raw))
		defer delete(lines)
		if len(lines) < 2 {
			return false
		}
		hdr := strings.fields(lines[0])
		defer delete(hdr)
		if len(hdr) < 6 + 32 {
			return false
		}
		seed, _ := strconv.parse_u64(hdr[0])
		pol := parse_policy(hdr[2])
		delay, _ := strconv.parse_int(hdr[3])
		mode := parse_mode(hdr[4])
		n_steps, _ := strconv.parse_int(hdr[5])

		blk: rs.Sigma_Block
		rs.sigma_block_init(&blk, pol, mode, u8(delay), u32(seed), seed, false) // legacy slot-only parity check
		for wi in 0 ..< 32 {
			rv, _ := strconv.parse_int(hdr[6 + wi])
			blk.core.residuals[wi] = u16(rv)
		}
		carry_res := blk.core.residuals

		first_div := -1
		div_field := ""
		case_mm := 0
		case_res_mm := 0
		pulses: [16]u32

		for si in 0 ..< n_steps {
			toks := strings.fields(lines[1 + si])
			defer delete(toks)
			if len(toks) < 18 {
				return false
			}
			x_u64, _ := strconv.parse_u64(toks[0])
			weak_i, _ := strconv.parse_int(toks[1])
			trap_i, _ := strconv.parse_int(toks[2])
			coin_i, _ := strconv.parse_int(toks[3])
			noisy_y, _ := strconv.parse_int(toks[4])
			exp_dis, _ := strconv.parse_int(toks[5])
			exp_n, _ := strconv.parse_int(toks[6])
			exp_cred, _ := strconv.parse_int(toks[7])
			exp_z, _ := strconv.parse_u64(toks[8])
			exp_k, _ := strconv.parse_int(toks[9])
			exp_rec, _ := strconv.parse_int(toks[10])
			exp_pred, _ := strconv.parse_int(toks[11])
			exp_key, _ := strconv.parse_u64(toks[12])
			exp_aslot, _ := strconv.parse_int(toks[13])
			exp_avote, _ := strconv.parse_int(toks[14])
			exp_sign, _ := strconv.parse_int(toks[15])
			exp_mcnt, _ := strconv.parse_int(toks[16])
			np, _ := strconv.parse_int(toks[17])
			for pi in 0 ..< np {
				pv, _ := strconv.parse_u64(toks[18 + pi])
				pulses[pi] = u32(pv)
			}

			// Verify carry/bounded transducer produces EXACT identical sensor words directly!
			if pol == .Carry || pol == .Bounded {
				pw := (weak_i != 0) != (trap_i != 0)
				for pi in 0 ..< np {
					w_in := pw if pi < 2 else (weak_i != 0)
					got_w := rs.sigma_sense_carry_mod32(u32(x_u64), w_in, &carry_res)
					if got_w != pulses[pi] {
						case_res_mm += 1
						if first_div < 0 {
							first_div = si
							div_field = "carry_pulse_word"
						}
					}
				}
			}

			pred, slot, exposure, dis, ok_b := rs.sigma_block_observe_words(&blk, pulses[:np], u32(coin_i), weak_i != 0)
			_ = rs.sigma_block_teach_delayed(&blk, slot, u8(noisy_y))
			got_z := blk.core.last_word
			got_rec := int(blk.core.last_recruited)
			got_key := blk.core.keys[slot]

			bad := ""
			if !ok_b { bad = "budget_violation" }
			else if int(dis) != exp_dis { bad = "disagreement" }
			else if int(exposure) != exp_n { bad = "exposure" }
			else if int(blk.core.credit) != exp_cred { bad = "credit" }
			else if got_z != u32(exp_z) { bad = "integrated_word" }
			else if int(slot) != exp_k { bad = "slot" }
			else if got_rec != exp_rec { bad = "recruited" }
			else if int(pred) != exp_pred { bad = "pred" }
			else if got_key != u32(exp_key) { bad = "prototype_key" }
			else if int(blk.core.sign) != exp_sign { bad = "mirror_sign" }
			else if int(blk.core.mirror_cnt) != exp_mcnt { bad = "mirror_counter" }
			else if exp_aslot >= 0 && int(blk.core.votes[exp_aslot]) != exp_avote { bad = "applied_vote" }

			if bad != "" {
				case_mm += 1
				if first_div < 0 {
					first_div = si
					div_field = bad
				}
			}
			total_steps += 1
		}
		total_mismatches += case_mm
		res_mismatches += case_res_mm
		comma := "," if fi + 1 < len(files) else ""
		fmt.sbprintf(&b, "    {{\"file\":\"%s\",\"steps\":%d,\"mismatches\":%d,\"carry_word_mismatches\":%d,\"first_div_tick\":%d,\"first_div_field\":\"%s\"}}%s\n",
			fname, n_steps, case_mm, case_res_mm, first_div, div_field, comma)
	}
	status := "PASS" if (total_mismatches == 0 && res_mismatches == 0) else "FAIL"
	fmt.sbprintf(&b, "  ],\n  \"total_steps\": %d,\n  \"total_mismatches\": %d,\n  \"carry_word_mismatches\": %d,\n  \"status\": \"%s\"\n}}\n",
		total_steps, total_mismatches, res_mismatches, status)
	err := os.write_entire_file(out_path, transmute([]u8)strings.to_string(b))
	return err == nil && total_mismatches == 0 && res_mismatches == 0
}

// Thread work item for G4 scaling ladder (zero inter-organism communication!).
Bench_Worker_Ctx :: struct {
	blks:      []rs.Sigma_Block,
	start:     int,
	end:       int,
	steps:     int,
	seed_base: u32,
	checksum:  u64,
}

bench_worker_proc :: proc(ctx: ^Bench_Worker_Ctx) {
	chk: u64 = 0
	for idx := ctx.start; idx < ctx.end; idx += 1 {
		blk := &ctx.blks[idx]
		rng := ctx.seed_base + u32(idx * 97 + 13)
		for s in 0 ..< ctx.steps {
			x := rs.sigma_rng_next(&rng)
			p, _, _, _ := rs.sigma_block_step_native(blk, x, (s & 1) != 0, false, u8(s & 1), &rng, rs.sigma_rng_next(&rng))
			chk ~= u64(p)
		}
		chk ~= rs.sigma_block_state_digest64(&blk.core)
	}
	ctx.checksum = chk
}

run_g4_bench :: proc(out_path: string) -> bool {
	b: strings.Builder
	strings.builder_init(&b)
	defer strings.builder_destroy(&b)

	// Measure core struct sizes & alignment
	fmt.sbprintf(&b, "{{\n  \"schema\": \"REALITY-SIGMA-A001-G4-BENCH-V01\",\n")
	fmt.sbprintf(&b, "  \"memory\": {{\n")
	fmt.sbprintf(&b, "    \"size_mother_anchor_64\": %d, \"align_mother\": %d,\n", size_of(rs.Sigma_Mother_Anchor_64), align_of(rs.Sigma_Mother_Anchor_64))
	fmt.sbprintf(&b, "    \"size_block_bus_64\": %d, \"align_bus\": %d,\n", size_of(rs.Sigma_Block_Bus_64), align_of(rs.Sigma_Block_Bus_64))
	fmt.sbprintf(&b, "    \"size_event_32\": %d, \"size_inspect_64\": %d,\n", size_of(rs.Sigma_Event_32), size_of(rs.Sigma_Inspect_64))
	fmt.sbprintf(&b, "    \"size_core_state\": %d, \"align_core_state\": %d,\n", size_of(rs.Sigma_Core_State), align_of(rs.Sigma_Core_State))
	fmt.sbprintf(&b, "    \"size_packed_512\": %d, \"size_counters\": %d,\n", size_of(rs.Sigma_Packed_512), size_of(rs.Sigma_Counters))
	fmt.sbprintf(&b, "    \"size_sigma_block\": %d, \"size_ckpt_bytes\": %d,\n", size_of(rs.Sigma_Block), rs.SIGMA_CKPT_BYTES)
	fmt.sbprintf(&b, "    \"size_obs_selector\": %d, \"size_cap_meta\": %d, \"size_history_bank\": %d, \"size_budget_learner\": %d\n",
		size_of(rs.Obs_Selector_State), size_of(rs.Capacity_Meta), size_of(rs.History_Bank), size_of(rs.Budget_Learner))
	fmt.sbprintf(&b, "  }},\n")

	// Checkpoint & restore microbench (10,000 cycles)
	cb: rs.Sigma_Block
	rs.sigma_block_init(&cb, .Cap, .Wide, 8, 4242)
	rng_c: u32 = 999
	for s in 0 ..< 200 {
		_, _, _, _ = rs.sigma_block_step_native(&cb, rs.sigma_rng_next(&rng_c), (s & 1) != 0, false, u8(s & 1), &rng_c, rs.sigma_rng_next(&rng_c))
	}
	ckbuf: [rs.SIGMA_CKPT_BYTES]u8
	t0 := time.now()
	for _ in 0 ..< 10000 {
		_ = rs.sigma_checkpoint(&cb, ckbuf[:])
	}
	ckpt_ns := time.duration_seconds(time.diff(t0, time.now())) * 1e9 / 10000.0
	t1 := time.now()
	rb: rs.Sigma_Block
	for _ in 0 ..< 10000 {
		_ = rs.sigma_restore(&rb, ckbuf[:])
	}
	rest_ns := time.duration_seconds(time.diff(t1, time.now())) * 1e9 / 10000.0
	fmt.sbprintf(&b, "  \"checkpoint_ns\": %.2f, \"restore_ns\": %.2f,\n", ckpt_ns, rest_ns)

	// Scaling ladder: 1, 16, 64, 256, 1024, 4096, 16384, 65536
	pops := [8]int{1, 16, 64, 256, 1024, 4096, 16384, 65536}
	steps_for := [8]int{200000, 50000, 16000, 8000, 4000, 1000, 500, 128}
	threads_for := [8]int{1, 1, 1, 1, 8, 8, 8, 8}
	fmt.sbprintf(&b, "  \"scaling_ladder\": [\n")
	for pi in 0 ..< 8 {
		pop := pops[pi]
		st := steps_for[pi]
		nt := threads_for[pi]
		blks := make([]rs.Sigma_Block, pop)
		for i in 0 ..< pop {
			rs.sigma_block_init(&blks[i], .Cap, .Wide, 8, u32(10000 + i))
		}
		ctxs := make([]Bench_Worker_Ctx, nt)
		chunk := (pop + nt - 1) / nt
		t_start := time.now()
		if nt == 1 {
			ctxs[0] = Bench_Worker_Ctx{blks = blks, start = 0, end = pop, steps = st, seed_base = 0xBEEF}
			bench_worker_proc(&ctxs[0])
		} else {
			th_handles := make([]^thread.Thread, nt)
			defer delete(th_handles)
			active := 0
			for wi in 0 ..< nt {
				lo := wi * chunk
				hi := min(lo + chunk, pop)
				if lo >= hi { break }
				ctxs[wi] = Bench_Worker_Ctx{blks = blks, start = lo, end = hi, steps = st, seed_base = 0xBEEF}
				th_handles[active] = thread.create_and_start_with_poly_data(&ctxs[wi], bench_worker_proc)
				active += 1
			}
			for wi in 0 ..< active {
				thread.join(th_handles[wi])
				thread.destroy(th_handles[wi])
			}
		}
		elapsed := time.duration_seconds(time.diff(t_start, time.now()))
		total_exp := u64(pop) * u64(st)
		tot_pulses: u64 = 0
		tot_popcnt: u64 = 0
		tot_plast: u64 = 0
		tot_teach: u64 = 0
		tot_clocks: u64 = 0
		tot_chk: u64 = 0
		for i in 0 ..< pop {
			tot_pulses += blks[i].counters.pulse_updates
			tot_popcnt += blks[i].counters.popcount_ops
			tot_plast += blks[i].counters.plast_writes
			tot_teach += blks[i].counters.teach_updates
			tot_clocks += blks[i].core.clocks_spent
		}
		for wi in 0 ..< nt {
			tot_chk ~= ctxs[wi].checksum
		}
		delete(ctxs)
		delete(blks)
		ns_per_exp := elapsed * 1e9 / f64(total_exp)
		exp_per_s := f64(total_exp) / max(elapsed, 1e-9)
		pulse_per_s := f64(tot_pulses) / max(elapsed, 1e-9)
		comma := "," if pi + 1 < 8 else ""
		fmt.sbprintf(&b, "    {{\"pop\":%d,\"steps\":%d,\"threads\":%d,\"total_exp\":%d,\"elapsed_s\":%.4f,\"ns_per_exp\":%.2f,\"exp_per_s\":%.0f,\"pulses_per_s\":%.0f,\"clocks_per_exp_x1000\":%d,\"popcnt_per_exp_x100\":%d,\"plast_writes_per_exp\":%d,\"teach_per_exp_x100\":%d,\"footprint_bytes\":%d,\"checksum\":%d}}%s\n",
			pop, st, nt, total_exp, elapsed, ns_per_exp, exp_per_s, pulse_per_s,
			(tot_clocks * 1000) / total_exp,
			(tot_popcnt * 100) / total_exp,
			tot_plast / total_exp,
			(tot_teach * 100) / total_exp,
			u64(pop) * u64(size_of(rs.Sigma_Block)),
			tot_chk, comma)
	}
	fmt.sbprintf(&b, "  ],\n  \"status\": \"PASS\"\n}}\n")
	err := os.write_entire_file(out_path, transmute([]u8)strings.to_string(b))
	return err == nil
}

main :: proc() {
	if len(os.args) < 3 {
		fmt.eprintln("usage: reality_sigma --parity <golden_dir> <out.json> | --bench <out.json> | --phase <out.json> | --g6 <out.json> | --g7 <out.json> | --g8 <out.json> | --g9 <out.json> | --g10 <out.json>")
		os.exit(2)
	}
	ok := false
	switch os.args[1] {
	case "--parity":
		if len(os.args) < 4 { os.exit(2) }
		ok = run_g3_parity(os.args[2], os.args[3])
	case "--bench":
		ok = run_g4_bench(os.args[2])
	case "--phase":
		ok = run_g5_phase(os.args[2])
	case "--g6":
		ok = run_g6_selector(os.args[2])
	case "--g7":
		ok = run_g7_capacity(os.args[2])
	case "--g8":
		ok = run_g8_history(os.args[2])
	case "--g9":
		ok = run_g9_budget(os.args[2])
	case "--g10":
		ok = run_g10_integration(os.args[2])
	case:
		fmt.eprintln("unknown mode:", os.args[1])
		os.exit(2)
	}
	if !ok {
		fmt.eprintln("FAILED:", os.args[1])
		os.exit(1)
	}
}
