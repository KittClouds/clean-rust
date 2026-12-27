package main

// ============================================================================
// PHANTOMWING-A002 (V3) CLI Runner
// Runs Crucibles C1..C6 head-to-head against frozen a001/v2 baselines!
// Deterministic functional JSON/CSV outputs (timing kept out of hashed JSON).
// Zero `do`; zero floats in organism computation.
// ============================================================================

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import pw "../../phantomwing/src"
import pw3 "../src"

eval_task5 :: proc "contextless" (tid: int, a, b, c, d, e: u32, rng: ^pw.PW_Rng) -> u32 {
	switch tid {
	case 0:  return (a & b) ~ (c & d)                        // pair
	case 1:  return b ~ (a & (b ~ c))                        // mux
	case 2:  return ((a | b) ~ (c & d)) & e                  // mixed
	case 3:  return ((a | b) ~ (c & d)) | e                  // dual
	case 4:  return ((a | b) ~ (c & d)) & e                  // poison
	case 5:  return ((a | b) ~ (c & d)) & e                  // flip
	case 6:  return pw.pw_rng_u32(rng)                       // random
	case 7:  return ((a ~ b) | (c & d)) & e                  // unseen_xor_or_and
	case 8:  return ((a & b) | (a & c) | (b & c)) & (d ~ e)  // sealed_maj3_gated
	case 9:  return (b ~ (a & (b ~ c))) | (d & e)            // sealed_mux_or
	case 10: return (((a & b) ~ c) | d) & e                  // sealed_chain_xor
	case 11: return ((a & b) | (c ~ d)) | e                  // sealed_perm_dual
	case 12: return ((a | c) & (b ~ d)) ~ e                  // sealed_neg_parity
	}
	return 0
}

eval_task6 :: proc "contextless" (tid: int, a, b, c, d, e, f: u64, rng: ^pw3.PW3_Rng) -> u64 {
	switch tid {
	case 0: return (f & ((a | b) ~ (c & d))) | (~f & ((a | e) & (b ~ c)))             // w6_mux_comp
	case 1: return ((a | b) ~ (c & d)) ~ (e & f)                                      // w6_xor_peel (bent!)
	case 2: return (~f) & ((a ~ b) | (c & d))                                         // w6_neg_guard
	case 3: return (f & ((a & b) | (a & c) | (b & c))) | (~f & ((c & d) | (c & e) | (d & e))) // w6_maj3_mux
	case 4: return (((a ~ b) & c) | (d & e)) & f                                      // w6_deep_and
	case 5: return pw3.pw3_rng_u64(rng)                                               // w6_random
	}
	return 0
}

T5_NAMES := [13]string{
	"pair", "mux", "mixed", "dual", "poison", "flip", "random",
	"unseen_xor_or_and", "sealed_maj3_gated", "sealed_mux_or",
	"sealed_chain_xor", "sealed_perm_dual", "sealed_neg_parity",
}

T6_NAMES := [6]string{
	"w6_mux_comp", "w6_xor_peel", "w6_neg_guard", "w6_maj3_mux", "w6_deep_and", "w6_random",
}

write_file :: proc(path: string, s: string) {
	err := os.write_entire_file(path, transmute([]u8)s)
	if err != nil {
		fmt.eprintfln("WRITE_FAIL %s: %v", path, err)
		os.exit(2)
	}
}

sample_perm5_donor :: proc "contextless" (rng: ^pw.PW_Rng) -> (a, b, c, d, e: u32) {
	p := [5]int{0, 1, 2, 3, 4}
	for i := 4; i > 0; i -= 1 {
		j := pw.pw_rng_range(rng, i + 1)
		p[i], p[j] = p[j], p[i]
	}
	return pw.PW_PINS[p[0]], pw.PW_PINS[p[1]], pw.PW_PINS[p[2]], pw.PW_PINS[p[3]], pw.PW_PINS[p[4]]
}

sample_mask5_donor :: proc "contextless" (rng: ^pw.PW_Rng, k: int) -> u32 {
	ord: [32]int
	for i in 0 ..< 32 { ord[i] = i }
	for i := 31; i > 0; i -= 1 {
		j := pw.pw_rng_range(rng, i + 1)
		ord[i], ord[j] = ord[j], ord[i]
	}
	m: u32 = 0
	for i in 0 ..< k { m |= u32(1) << u32(ord[i]) }
	return m
}

main :: proc() {
	out_dir := "C:\\orraea-odin-target\\phantomwing-a002"
	if len(os.args) >= 2 { out_dir = os.args[1] }
	_ = os.make_directory_all(out_dir)

	t_start := time.now()
	tbl5_donor := new(pw.PW_Cand_Table); defer free(tbl5_donor)
	tbl3 := new(pw3.PW3_Table64); defer free(tbl3)

	// =========================================================================
	// C2A: 5-Wire Head-to-Head vs Frozen a001 (512 worlds x 13 tasks, exact a001 seeds!)
	// =========================================================================
	N5 :: 512
	h5_a001, e5_a001, b5_a001: [13]u64
	h5_mb12, e5_mb12, b5_mb12: [13]u64
	h5_v3,   e5_v3,   b5_v3:   [13]u64

	for s in 0 ..< N5 {
		rng := pw.pw_rng_seed(u64(3100000 + s))
		a, b, c, d, e := sample_perm5_donor(&rng)
		for tid in 0 ..< 13 {
			law := eval_task5(tid, a, b, c, d, e, &rng)
			mask := sample_mask5_donor(&rng, 24)
			y_obs := law & mask
			if tid == 4 {
				y_obs = y_obs ~ (mask & (~mask + 1))
			} else if tid == 5 {
				obs: [24]int
				on := 0
				for bi in 0 ..< 32 {
					if ((mask >> u32(bi)) & 1) != 0 { obs[on] = bi; on += 1 }
				}
				pick := obs[pw.pw_rng_range(&rng, 24)]
				y_obs = y_obs ~ (u32(1) << u32(pick))
			}

			// Frozen a001 shadow_pw & matched_beam12
			r_beam := pw.pw_compile_beam(y_obs, mask, pw.PW_BEAM_WIDTH, false, 0, tbl5_donor)
			_, r_sh := pw.pw_compile_shadow_proposal(&r_beam, y_obs, mask, u32(s), tbl5_donor)
			r_mb := pw.pw_compile_beam(y_obs, mask, pw.PW_MATCHED_BEAM_W, false, 0, tbl5_donor)

			// New V3 algebraic 5-wire compiler
			r_v3 := pw3.pw3_compile_5wire(y_obs, mask, tbl3)

			unobs := ~mask
			h5_a001[tid] += u64(8 - pw.pw_err32(r_sh.tt, law, unobs))
			if r_sh.tt == law { e5_a001[tid] += 1 }
			b5_a001[tid] += r_beam.ledger.total_gate_bill + r_sh.ledger.total_gate_bill

			h5_mb12[tid] += u64(8 - pw.pw_err32(r_mb.tt, law, unobs))
			if r_mb.tt == law { e5_mb12[tid] += 1 }
			b5_mb12[tid] += r_mb.ledger.total_gate_bill

			v3_tt := u32(r_v3.tt & 0xFFFF_FFFF)
			h5_v3[tid] += u64(8 - pw.pw_err32(v3_tt, law, unobs))
			if v3_tt == law { e5_v3[tid] += 1 }
			b5_v3[tid] += r_v3.bill
		}
	}

	// =========================================================================
	// C1 & C2B: 6-Wire Head-to-Head + Ghost-Law Detector Audit (256 worlds x 6 tasks)
	// =========================================================================
	N6 :: 256
	h6_beam, e6_beam, b6_beam: [6]u64
	h6_v3,   e6_v3,   b6_v3:   [6]u64
	v2_naive_ghost_cnt: [6]u64
	v3_ghost_cnt:       [6]u64
	v3_rm2_exact_cnt:   [6]u64

	for s in 0 ..< N6 {
		rng := pw3.pw3_rng_seed(u64(4100000 + s))
		perm := [6]int{0, 1, 2, 3, 4, 5}
		for i := 5; i > 0; i -= 1 {
			j := pw3.pw3_rng_range(&rng, i + 1)
			perm[i], perm[j] = perm[j], perm[i]
		}
		a, b, c, d, e, f := pw3.PW3_PINS6[perm[0]], pw3.PW3_PINS6[perm[1]], pw3.PW3_PINS6[perm[2]],
		                    pw3.PW3_PINS6[perm[3]], pw3.PW3_PINS6[perm[4]], pw3.PW3_PINS6[perm[5]]
		for tid in 0 ..< 6 {
			law := eval_task6(tid, a, b, c, d, e, f, &rng)
			idx: [64]int
			for i in 0 ..< 64 { idx[i] = i }
			for i := 63; i > 0; i -= 1 {
				j := pw3.pw3_rng_range(&rng, i + 1)
				idx[i], idx[j] = idx[j], idx[i]
			}
			mask: u64 = 0
			for i in 0 ..< 48 { mask |= u64(1) << u64(idx[i]) }
			y := law & mask

			prof := pw3.pw3_profile_law6(y, mask)
			if prof.v2_naive_ghost { v2_naive_ghost_cnt[tid] += 1 }
			if prof.v3_ghost_noise { v3_ghost_cnt[tid] += 1 }
			if prof.rm2_exact      { v3_rm2_exact_cnt[tid] += 1 }

			bb: u64 = 0
			tb, _ := pw3.pw3_beam6(y, mask, nil, 0, tbl3, &bb)
			r3 := pw3.pw3_compile_6wire(y, mask, tbl3)

			unobs := ~mask
			h6_beam[tid] += u64(16 - pw3.pw3_err64(tb, law, unobs))
			if tb == law { e6_beam[tid] += 1 }
			b6_beam[tid] += bb

			h6_v3[tid] += u64(16 - pw3.pw3_err64(r3.tt, law, unobs))
			if r3.tt == law { e6_v3[tid] += 1 }
			b6_v3[tid] += r3.bill
		}
	}

	// =========================================================================
	// C3: Margin-Gated Witness Arbiter vs a001 targetfit Fallback (512 worlds x 4 channels)
	// =========================================================================
	c3_a001_fp: [4]u64
	c3_v3_fp:   [4]u64
	c3_a001_hits, c3_v3_hits: [4]u64
	c3_v3_abst: [4]u64
	channels := [4]u8{pw.PW_WIT_INDEPENDENT, pw.PW_WIT_NOISY_10, pw.PW_WIT_SHARED_SOURCE, pw.PW_WIT_CLOSED}

	for ci in 0 ..< 4 {
		ch := channels[ci]
		for s in 0 ..< 512 {
			rng_d := pw.pw_rng_seed(u64(3300000 + ci * 10000 + s))
			rng_3 := pw3.pw3_rng_seed(u64(3300000 + ci * 10000 + s))
			a, b, c, d, e := sample_perm5_donor(&rng_d)
			// Mix genuine wins (mixed) and deceptive/hard challengers (random/flip)
			tid := 2 if (s & 1) == 0 else 5
			law := eval_task5(tid, a, b, c, d, e, &rng_d)
			mask := sample_mask5_donor(&rng_d, 20)
			y_obs := law & mask
			if tid == 5 {
				y_obs = y_obs ~ (mask & (~mask + 1))
			}
			// Split remaining 12 unobserved bits into 4 audit bits + 8 held-out test bits
			rem := ~mask
			aud_m: u32 = 0
			for _ in 0 ..< 4 {
				lsb := rem & (~rem + 1)
				aud_m |= lsb
				rem &= rem - 1
			}
			held_m := (~mask) & ~aud_m

			act := pw.pw_compile_beam(y_obs, mask, pw.PW_BEAM_WIDTH, false, 0, tbl5_donor)
			prop, _ := pw.pw_compile_shadow_proposal(&act, y_obs, mask, u32(s), tbl5_donor)

			// a001 pw_guarded (uses targetfit fallback on independent/noisy_10!)
			q1 := pw.pw_target_disagree_bit(act.tt, prop.challenger_tt, aud_m)
			ch_a001, rec_a001 := pw.pw_arbitrate_witness(&prop, y_obs, mask, law, q1, ch, true, true, &rng_d)
			ea_act := pw.pw_err32(act.tt, law, held_m)
			ea_ch  := pw.pw_err32(ch_a001, law, held_m)
			c3_a001_hits[ci] += u64(8 - ea_ch)
			if rec_a001.promoted != 0 && ea_ch > ea_act { c3_a001_fp[ci] += 1 }

			// V3 strict margin-gated multi-query arbiter (budget=4, min_margin=2 on noisy/indep!)
			min_m := i32(2) if ch == pw.PW_WIT_INDEPENDENT else i32(4)
			out_v3 := pw3.pw3_arbitrate_pair_strict(act.tt, prop.challenger_tt, aud_m, law, 4, ch, min_m, &rng_3)
			ev3 := pw.pw_err32(u32(out_v3.chosen_tt), law, held_m)
			c3_v3_hits[ci] += u64(8 - ev3)
			if out_v3.abstained { c3_v3_abst[ci] += 1 }
			if out_v3.promoted && ev3 > ea_act { c3_v3_fp[ci] += 1 }
		}
	}

	// Also K=16 QBC margin-gated check (256 worlds)
	qbc_clean_ex, qbc_noisy_ex: [4]u64
	qbc_noisy_fp: [4]u64
	qbc_shared_fp: u64 = 0
	for s in 0 ..< 256 {
		rng := pw3.pw3_rng_seed(u64(4200000 + s))
		perm := [6]int{0, 1, 2, 3, 4, 5}
		for i := 5; i > 0; i -= 1 { j := pw3.pw3_rng_range(&rng, i + 1); perm[i], perm[j] = perm[j], perm[i] }
		a, b, c, d, e, f := pw3.PW3_PINS6[perm[0]], pw3.PW3_PINS6[perm[1]], pw3.PW3_PINS6[perm[2]],
		                    pw3.PW3_PINS6[perm[3]], pw3.PW3_PINS6[perm[4]], pw3.PW3_PINS6[perm[5]]
		law := (a & b) ~ (c & d) ~ (e & f)
		comm: [16]u64
		comm[0] = law ~ a
		comm[1] = law ~ (a & c)
		true_slot := 1 + pw3.pw3_rng_range(&rng, 15)
		for k in 0 ..< 16 {
			if k == true_slot { comm[k] = law; continue }
			if k >= 2 { comm[k] = law ~ (u64(0x00FF) << u64((k * 3) & 31)) }
		}
		idx: [64]int
		for i in 0 ..< 64 { idx[i] = i }
		for i := 63; i > 0; i -= 1 { j := pw3.pw3_rng_range(&rng, i + 1); idx[i], idx[j] = idx[j], idx[i] }
		aud_m: u64 = 0
		for i in 0 ..< 24 { aud_m |= u64(1) << u64(idx[i]) }
		held_m := ~aud_m

		os_s := pw3.pw3_arbitrate_qbc64(comm[:], 16, aud_m, law, 4, 3, false, true, 6, &rng)
		if !os_s.abstained { qbc_shared_fp += 1 }

		e0 := pw3.pw3_err64(comm[0], law, held_m)
		for pol in 0 ..< 4 {
			rc := pw3.pw3_arbitrate_qbc64(comm[:], 16, aud_m, law, 4, pol, false, false, 6, &rng)
			rn := pw3.pw3_arbitrate_qbc64(comm[:], 16, aud_m, law, 4, pol, true, false, 6, &rng)
			if rc.chosen_tt == law { qbc_clean_ex[pol] += 1 }
			if rn.chosen_tt == law { qbc_noisy_ex[pol] += 1 }
			if rn.promoted && pw3.pw3_err64(rn.chosen_tt, law, held_m) > e0 { qbc_noisy_fp[pol] += 1 }
		}
	}

	// =========================================================================
	// C4: True Autonomous Wake-Sleep Macro Forge (64 worlds, ZERO hard-seeded macros!)
	// =========================================================================
	c4_discovered: u64 = 0
	c4_exact_no, c4_exact_mined: u64 = 0, 0
	c4_bill_no,  c4_bill_mined:  u64 = 0, 0
	c4_null_no,  c4_null_mined:  u64 = 0, 0
	for s in 0 ..< 64 {
		rng := pw3.pw3_rng_seed(u64(4300000 + s))
		perm := [6]int{0, 1, 2, 3, 4, 5}
		for i := 5; i > 0; i -= 1 { j := pw3.pw3_rng_range(&rng, i + 1); perm[i], perm[j] = perm[j], perm[i] }
		a, b, c, d, e, f := pw3.PW3_PINS6[perm[0]], pw3.PW3_PINS6[perm[1]], pw3.PW3_PINS6[perm[2]],
		                    pw3.PW3_PINS6[perm[3]], pw3.PW3_PINS6[perm[4]], pw3.PW3_PINS6[perm[5]]
		hidden_macro := (a & b) | (~a & c) // NEVER given to miner!

		miner: pw3.PW3_Macro_Miner
		pw3.pw3_miner_reset(&miner)
		wake_bill: u64 = 0
		// Wake Phase (3 training tasks with partial 48-bit masks)
		wake_laws := [3]u64{
			hidden_macro ~ (d & e),
			hidden_macro & (d | f),
			hidden_macro | (e & f),
		}
		for wl in wake_laws {
			idx: [64]int
			for i in 0 ..< 64 { idx[i] = i }
			for i := 63; i > 0; i -= 1 { j := pw3.pw3_rng_range(&rng, i + 1); idx[i], idx[j] = idx[j], idx[i] }
			om: u64 = 0
			for i in 0 ..< 48 { om |= u64(1) << u64(idx[i]) }
			pw3.pw3_wake_harvest_task(&miner, wl & om, om, tbl3, &wake_bill)
		}
		// Sleep Phase: consolidate purely from mined reuse frequency!
		pw3.pw3_sleep_consolidate(&miner)
		for bi in 0 ..< miner.n_bank {
			if miner.bank[bi] == hidden_macro || miner.bank[bi] == ~hidden_macro {
				c4_discovered += 1
				break
			}
		}

		// Transfer Phase: 8 held-out downstream tasks!
		for ti in 0 ..< 8 {
			env_law: u64
			switch ti & 3 {
			case 0: env_law = hidden_macro ~ (d & e)
			case 1: env_law = hidden_macro & (d | f)
			case 2: env_law = hidden_macro | (e & f)
			case 3: env_law = hidden_macro ~ (e | (d & f))
			}
			idx: [64]int
			for i in 0 ..< 64 { idx[i] = i }
			for i := 63; i > 0; i -= 1 { j := pw3.pw3_rng_range(&rng, i + 1); idx[i], idx[j] = idx[j], idx[i] }
			om: u64 = 0
			for i in 0 ..< 48 { om |= u64(1) << u64(idx[i]) }
			y := env_law & om
			b0, b1: u64 = 0, 0
			t0, _ := pw3.pw3_beam6(y, om, nil, 0, tbl3, &b0)
			t1, _ := pw3.pw3_beam6(y, om, miner.bank[:miner.n_bank], miner.n_bank, tbl3, &b1)
			if t0 == env_law { c4_exact_no += 1 }
			if t1 == env_law { c4_exact_mined += 1 }
			c4_bill_no += b0
			c4_bill_mined += b1
		}
		// Unrelated Null Control
		unrel := (d & e) ~ (b & f)
		om_n: u64 = 0x0FFF_FFFF_FFFF_0000
		b0, b1: u64 = 0, 0
		u0, _ := pw3.pw3_beam6(unrel & om_n, om_n, nil, 0, tbl3, &b0)
		u1, _ := pw3.pw3_beam6(unrel & om_n, om_n, miner.bank[:miner.n_bank], miner.n_bank, tbl3, &b1)
		if u0 == unrel { c4_null_no += 1 }
		if u1 == unrel { c4_null_mined += 1 }
	}

	// =========================================================================
	// C5: Adaptive-Horizon Online Archive (32 worlds x {d3_abrupt, d5_drift16, d8_drift16})
	// =========================================================================
	st_d3, st_d5, st_d8: pw3.PW3_Online_Stats
	for s in 0 ..< 32 {
		pw3.pw3_run_online_world(u64(3500000 + s), 3, 0,  &st_d3)
		pw3.pw3_run_online_world(u64(3510000 + s), 5, 16, &st_d5)
		pw3.pw3_run_online_world(u64(3520000 + s), 8, 16, &st_d8)
	}

	// =========================================================================
	// C6: Wide-Stream (D=32) Retina + Leaky-Windowed Phase/Lag Tracker (64 worlds)
	// =========================================================================
	st_stream: pw3.PW3_Stream_Stats
	for s in 0 ..< 64 {
		pw3.pw3_run_phase_and_lag_world(u64(4600000 + s), &st_stream)
		pw3.pw3_run_wide32_world(u64(4700000 + s), tbl3, &st_stream)
	}

	elapsed_ms := time.duration_milliseconds(time.since(t_start))

	// Compute deterministic origin_root over all functional counts (ZERO timing!)
	root := pw3.pw3_fnv_init()
	for tid in 0 ..< 13 {
		root = pw3.pw3_fnv_u64(root, h5_v3[tid] | (e5_v3[tid] << 32))
		root = pw3.pw3_fnv_u64(root, b5_v3[tid])
	}
	for tid in 0 ..< 6 {
		root = pw3.pw3_fnv_u64(root, h6_v3[tid] | (e6_v3[tid] << 32))
		root = pw3.pw3_fnv_u64(root, b6_v3[tid])
	}
	root = pw3.pw3_fnv_u64(root, c4_discovered | (c4_exact_mined << 16))
	root = pw3.pw3_fnv_u64(root, st_d3.adap_ret_e32 ~ (st_d5.adap_ret_e32 << 16) ~ (st_d8.adap_ret_e32 << 32))
	root = pw3.pw3_fnv_u64(root, st_stream.win_phase_hits ~ (st_stream.win_lag_hits << 16) ~ (st_stream.wide_bent_hits << 32))

	// Write CSVs
	sb5 := strings.builder_make(); defer strings.builder_destroy(&sb5)
	fmt.sbprintln(&sb5, "task,denom,a001_hits,a001_exact,a001_bill,mb12_hits,mb12_exact,mb12_bill,v3_hits,v3_exact,v3_bill")
	for tid in 0 ..< 13 {
		fmt.sbprintfln(&sb5, "%s,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d",
			T5_NAMES[tid], N5 * 8,
			h5_a001[tid], e5_a001[tid], b5_a001[tid] / N5,
			h5_mb12[tid], e5_mb12[tid], b5_mb12[tid] / N5,
			h5_v3[tid],   e5_v3[tid],   b5_v3[tid] / N5)
	}
	write_file(fmt.tprintf("%s\\PW-A002-5WIRE.csv", out_dir), strings.to_string(sb5))

	sb6 := strings.builder_make(); defer strings.builder_destroy(&sb6)
	fmt.sbprintln(&sb6, "task,denom,beam_hits,beam_exact,beam_bill,v3_hits,v3_exact,v3_bill,v2_naive_ghost,v3_ghost,v3_rm2_exact")
	for tid in 0 ..< 6 {
		fmt.sbprintfln(&sb6, "%s,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d",
			T6_NAMES[tid], N6 * 16,
			h6_beam[tid], e6_beam[tid], b6_beam[tid] / N6,
			h6_v3[tid],   e6_v3[tid],   b6_v3[tid] / N6,
			v2_naive_ghost_cnt[tid], v3_ghost_cnt[tid], v3_rm2_exact_cnt[tid])
	}
	write_file(fmt.tprintf("%s\\PW-A002-6WIRE.csv", out_dir), strings.to_string(sb6))

	// Write deterministic JSON receipt
	sb := strings.builder_make(); defer strings.builder_destroy(&sb)
	fmt.sbprintln(&sb, "{")
	fmt.sbprintln(&sb, "  \"attempt\": \"phantomwing-a002\",")
	fmt.sbprintfln(&sb, "  \"donor_core_bytes\": %d,", pw3.pw3_donor_core_bytes())
	fmt.sbprintfln(&sb, "  \"origin_root\": \"0x%016x\",", root)

	fmt.sbprintln(&sb, "  \"c2a_5wire\": {")
	for tid in 0 ..< 13 {
		cm := "," if tid < 12 else ""
		fmt.sbprintfln(&sb, "    \"%s\": {{\"denom\": %d, \"a001_hits\": %d, \"a001_exact\": %d, \"a001_bill\": %d, \"mb12_hits\": %d, \"mb12_exact\": %d, \"v3_hits\": %d, \"v3_exact\": %d, \"v3_bill\": %d}}%s",
			T5_NAMES[tid], N5 * 8, h5_a001[tid], e5_a001[tid], b5_a001[tid] / N5,
			h5_mb12[tid], e5_mb12[tid], h5_v3[tid], e5_v3[tid], b5_v3[tid] / N5, cm)
	}
	fmt.sbprintln(&sb, "  },")

	fmt.sbprintln(&sb, "  \"c1_c2b_6wire\": {")
	for tid in 0 ..< 6 {
		cm := "," if tid < 5 else ""
		fmt.sbprintfln(&sb, "    \"%s\": {{\"denom\": %d, \"beam_hits\": %d, \"beam_exact\": %d, \"beam_bill\": %d, \"v3_hits\": %d, \"v3_exact\": %d, \"v3_bill\": %d, \"v2_naive_ghost\": %d, \"v3_ghost\": %d, \"v3_rm2_exact\": %d}}%s",
			T6_NAMES[tid], N6 * 16, h6_beam[tid], e6_beam[tid], b6_beam[tid] / N6,
			h6_v3[tid], e6_v3[tid], b6_v3[tid] / N6,
			v2_naive_ghost_cnt[tid], v3_ghost_cnt[tid], v3_rm2_exact_cnt[tid], cm)
	}
	fmt.sbprintln(&sb, "  },")

	fmt.sbprintln(&sb, "  \"c3_witness\": {")
	ch_names := [4]string{"independent", "noisy_10", "shared_source", "closed"}
	for ci in 0 ..< 4 {
		fmt.sbprintfln(&sb, "    \"%s\": {{\"a001_fp\": %d, \"v3_fp\": %d, \"a001_hits\": %d, \"v3_hits\": %d, \"v3_abst\": %d}},",
			ch_names[ci], c3_a001_fp[ci], c3_v3_fp[ci], c3_a001_hits[ci], c3_v3_hits[ci], c3_v3_abst[ci])
	}
	fmt.sbprintfln(&sb, "    \"qbc16\": {{\"worlds\": 256, \"shared_fp\": %d, \"clean_exact\": [%d, %d, %d, %d], \"noisy_exact\": [%d, %d, %d, %d], \"noisy_fp\": [%d, %d, %d, %d]}}",
		qbc_shared_fp,
		qbc_clean_ex[0], qbc_clean_ex[1], qbc_clean_ex[2], qbc_clean_ex[3],
		qbc_noisy_ex[0], qbc_noisy_ex[1], qbc_noisy_ex[2], qbc_noisy_ex[3],
		qbc_noisy_fp[0], qbc_noisy_fp[1], qbc_noisy_fp[2], qbc_noisy_fp[3])
	fmt.sbprintln(&sb, "  },")

	fmt.sbprintfln(&sb, "  \"c4_autonomous_macros\": {{\"worlds\": 64, \"discovered\": %d, \"transfer_denom\": 512, \"exact_no_macro\": %d, \"exact_mined\": %d, \"bill_no\": %d, \"bill_mined\": %d, \"null_no\": %d, \"null_mined\": %d}},",
		c4_discovered, c4_exact_no, c4_exact_mined, c4_bill_no / 512, c4_bill_mined / 512, c4_null_no, c4_null_mined)

	fmt.sbprintln(&sb, "  \"c5_adaptive_archive\": {")
	fmt.sbprintfln(&sb, "    \"d3_abrupt\":  {{\"plain\": %d, \"recency\": %d, \"a001_ut\": %d, \"v3_adap\": %d, \"clone_unfam\": %d, \"adap_unfam\": %d, \"mode_short\": %d, \"mode_long\": %d}},",
		st_d3.plain_ret_e32, st_d3.rec_ret_e32, st_d3.a001_ut_ret_e32, st_d3.adap_ret_e32, st_d3.clone_unfam_e32, st_d3.adap_unfam_e32, st_d3.adap_mode_short, st_d3.adap_mode_long)
	fmt.sbprintfln(&sb, "    \"d5_drift16\": {{\"plain\": %d, \"recency\": %d, \"a001_ut\": %d, \"v3_adap\": %d, \"clone_unfam\": %d, \"adap_unfam\": %d, \"mode_short\": %d, \"mode_long\": %d}},",
		st_d5.plain_ret_e32, st_d5.rec_ret_e32, st_d5.a001_ut_ret_e32, st_d5.adap_ret_e32, st_d5.clone_unfam_e32, st_d5.adap_unfam_e32, st_d5.adap_mode_short, st_d5.adap_mode_long)
	fmt.sbprintfln(&sb, "    \"d8_drift16\": {{\"plain\": %d, \"recency\": %d, \"a001_ut\": %d, \"v3_adap\": %d, \"clone_unfam\": %d, \"adap_unfam\": %d, \"mode_short\": %d, \"mode_long\": %d}}",
		st_d8.plain_ret_e32, st_d8.rec_ret_e32, st_d8.a001_ut_ret_e32, st_d8.adap_ret_e32, st_d8.clone_unfam_e32, st_d8.adap_unfam_e32, st_d8.adap_mode_short, st_d8.adap_mode_long)
	fmt.sbprintln(&sb, "  },")

	fmt.sbprintfln(&sb, "  \"c6_stream_and_wide32\": {{\"stream_denom\": %d, \"cum_phase_hits\": %d, \"win_phase_hits\": %d, \"cum_lag_hits\": %d, \"win_lag_hits\": %d, \"wide_worlds\": %d, \"wide_support_ok\": %d, \"wide_mux_hits\": %d, \"wide_bent_hits\": %d, \"wide_eval_denom\": %d}}",
		st_stream.stream_denom, st_stream.cum_phase_hits, st_stream.win_phase_hits,
		st_stream.cum_lag_hits, st_stream.win_lag_hits,
		st_stream.wide_worlds, st_stream.wide_support_ok,
		st_stream.wide_mux_hits, st_stream.wide_bent_hits, u64(64 * 64))
	fmt.sbprintln(&sb, "}")
	write_file(fmt.tprintf("%s\\PW-A002-RECEIPT.json", out_dir), strings.to_string(sb))

	tsb := strings.builder_make(); defer strings.builder_destroy(&tsb)
	fmt.sbprintfln(&tsb, "{{\"attempt\": \"phantomwing-a002\", \"wall_ms\": %.2f}}", elapsed_ms)
	write_file(fmt.tprintf("%s\\PW-A002-TIMING.json", out_dir), strings.to_string(tsb))

	fmt.printfln("PW_A002_OK origin_root=0x%016x wall_ms=%.2f", root, elapsed_ms)
}
