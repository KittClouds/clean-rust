package main

// ============================================================================
// PHANTOMWING-A003 (V3.1 · Hillclimbed) CLI Runner
// Runs ALL C1..C6 matched crucibles (vs a001, v2, and a002) PLUS brand-new
// unseen stress Crucible C7 (u6_neg2_and, u6_xor_mux_deep, u6_bent_noisy1,
// and Wide D=64 Sparse Bent Retina!).
// Deterministic functional JSON/CSV outputs. Zero `do`.
// ============================================================================

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import pw "../../phantomwing/src"
import pw4 "../src"

eval_task5 :: proc "contextless" (tid: int, a, b, c, d, e: u32, rng: ^pw.PW_Rng) -> u32 {
	switch tid {
	case 0:  return (a & b) ~ (c & d)
	case 1:  return b ~ (a & (b ~ c))
	case 2:  return ((a | b) ~ (c & d)) & e
	case 3:  return ((a | b) ~ (c & d)) | e
	case 4:  return ((a | b) ~ (c & d)) & e
	case 5:  return ((a | b) ~ (c & d)) & e
	case 6:  return pw.pw_rng_u32(rng)
	case 7:  return ((a ~ b) | (c & d)) & e
	case 8:  return ((a & b) | (a & c) | (b & c)) & (d ~ e)
	case 9:  return (b ~ (a & (b ~ c))) | (d & e)
	case 10: return (((a & b) ~ c) | d) & e
	case 11: return ((a & b) | (c ~ d)) | e
	case 12: return ((a | c) & (b ~ d)) ~ e
	}
	return 0
}

eval_task6 :: proc "contextless" (tid: int, a, b, c, d, e, f: u64, rng: ^pw4.PW4_Rng) -> u64 {
	switch tid {
	case 0: return (f & ((a | b) ~ (c & d))) | (~f & ((a | e) & (b ~ c)))
	case 1: return ((a | b) ~ (c & d)) ~ (e & f)
	case 2: return (~f) & ((a ~ b) | (c & d))
	case 3: return (f & ((a & b) | (a & c) | (b & c))) | (~f & ((c & d) | (c & e) | (d & e)))
	case 4: return (((a ~ b) & c) | (d & e)) & f
	case 5: return pw4.pw4_rng_u64(rng)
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
	if err != nil { fmt.eprintfln("WRITE_FAIL %s: %v", path, err); os.exit(2) }
}

sample_perm5_donor :: proc "contextless" (rng: ^pw.PW_Rng) -> (a, b, c, d, e: u32) {
	p := [5]int{0, 1, 2, 3, 4}
	for i := 4; i > 0; i -= 1 { j := pw.pw_rng_range(rng, i + 1); p[i], p[j] = p[j], p[i] }
	return pw.PW_PINS[p[0]], pw.PW_PINS[p[1]], pw.PW_PINS[p[2]], pw.PW_PINS[p[3]], pw.PW_PINS[p[4]]
}

sample_mask5_donor :: proc "contextless" (rng: ^pw.PW_Rng, k: int) -> u32 {
	ord: [32]int
	for i in 0 ..< 32 { ord[i] = i }
	for i := 31; i > 0; i -= 1 { j := pw.pw_rng_range(rng, i + 1); ord[i], ord[j] = ord[j], ord[i] }
	m: u32 = 0
	for i in 0 ..< k { m |= u32(1) << u32(ord[i]) }
	return m
}

main :: proc() {
	out_dir := "C:\\orraea-odin-target\\phantomwing-a003"
	if len(os.args) >= 2 { out_dir = os.args[1] }
	_ = os.make_directory_all(out_dir)

	t_start := time.now()
	tbl5_donor := new(pw.PW_Cand_Table); defer free(tbl5_donor)
	tbl4 := new(pw4.PW4_Table64); defer free(tbl4)

	// ---- C2A: 5-Wire Head-to-Head vs Frozen a001 (512 worlds x 13 tasks) ----
	N5 :: 512
	h5_a001, e5_a001, b5_a001: [13]u64
	h5_mb12, e5_mb12:          [13]u64
	h5_v4,   e5_v4,   b5_v4:   [13]u64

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
				for bi in 0 ..< 32 { if ((mask >> u32(bi)) & 1) != 0 { obs[on] = bi; on += 1 } }
				pick := obs[pw.pw_rng_range(&rng, 24)]
				y_obs = y_obs ~ (u32(1) << u32(pick))
			}

			r_beam := pw.pw_compile_beam(y_obs, mask, pw.PW_BEAM_WIDTH, false, 0, tbl5_donor)
			_, r_sh := pw.pw_compile_shadow_proposal(&r_beam, y_obs, mask, u32(s), tbl5_donor)
			r_mb := pw.pw_compile_beam(y_obs, mask, pw.PW_MATCHED_BEAM_W, false, 0, tbl5_donor)
			r_v4 := pw4.pw4_compile_5wire(y_obs, mask, tbl4)

			unobs := ~mask
			h5_a001[tid] += u64(8 - pw.pw_err32(r_sh.tt, law, unobs))
			if r_sh.tt == law { e5_a001[tid] += 1 }
			b5_a001[tid] += r_beam.ledger.total_gate_bill + r_sh.ledger.total_gate_bill

			h5_mb12[tid] += u64(8 - pw.pw_err32(r_mb.tt, law, unobs))
			if r_mb.tt == law { e5_mb12[tid] += 1 }

			v4_tt := u32(r_v4.tt & 0xFFFF_FFFF)
			h5_v4[tid] += u64(8 - pw.pw_err32(v4_tt, law, unobs))
			if v4_tt == law { e5_v4[tid] += 1 }
			b5_v4[tid] += r_v4.bill
		}
	}

	// ---- C1 & C2B: 6-Wire Head-to-Head + Split-Inconsistency Ghost Gate (256 worlds x 6 tasks) ----
	N6 :: 256
	h6_beam, e6_beam, b6_beam: [6]u64
	h6_v4,   e6_v4,   b6_v4:   [6]u64
	v2_naive_ghost_cnt, v4_ghost_cnt, v4_rm2_exact_cnt: [6]u64

	for s in 0 ..< N6 {
		rng := pw4.pw4_rng_seed(u64(4100000 + s))
		perm := [6]int{0, 1, 2, 3, 4, 5}
		for i := 5; i > 0; i -= 1 { j := pw4.pw4_rng_range(&rng, i + 1); perm[i], perm[j] = perm[j], perm[i] }
		a, b, c, d, e, f := pw4.PW4_PINS6[perm[0]], pw4.PW4_PINS6[perm[1]], pw4.PW4_PINS6[perm[2]],
		                    pw4.PW4_PINS6[perm[3]], pw4.PW4_PINS6[perm[4]], pw4.PW4_PINS6[perm[5]]
		for tid in 0 ..< 6 {
			law := eval_task6(tid, a, b, c, d, e, f, &rng)
			idx: [64]int
			for i in 0 ..< 64 { idx[i] = i }
			for i := 63; i > 0; i -= 1 { j := pw4.pw4_rng_range(&rng, i + 1); idx[i], idx[j] = idx[j], idx[i] }
			mask: u64 = 0
			for i in 0 ..< 48 { mask |= u64(1) << u64(idx[i]) }
			y := law & mask

			pb: u64 = 0
			prof := pw4.pw4_profile_law6(y, mask, &pb)
			if prof.v2_naive_ghost { v2_naive_ghost_cnt[tid] += 1 }
			if prof.v4_ghost_noise { v4_ghost_cnt[tid] += 1 }
			if prof.rm2_exact      { v4_rm2_exact_cnt[tid] += 1 }

			bb: u64 = 0
			tb, _ := pw4.pw4_beam6(y, mask, nil, 0, tbl4, &bb)
			r4 := pw4.pw4_compile_6wire(y, mask, tbl4)

			unobs := ~mask
			h6_beam[tid] += u64(16 - pw4.pw4_err64(tb, law, unobs))
			if tb == law { e6_beam[tid] += 1 }
			b6_beam[tid] += bb

			h6_v4[tid] += u64(16 - pw4.pw4_err64(r4.tt, law, unobs))
			if r4.tt == law { e6_v4[tid] += 1 }
			b6_v4[tid] += r4.bill
		}
	}

	// ---- C3: Active SPRT Witness Arbiter vs a001 (512 worlds x 4 channels) ----
	c3_a001_fp, c3_v4_fp, c3_a001_hits, c3_v4_hits, c3_v4_abst: [4]u64
	channels := [4]u8{pw.PW_WIT_INDEPENDENT, pw.PW_WIT_NOISY_10, pw.PW_WIT_SHARED_SOURCE, pw.PW_WIT_CLOSED}
	for ci in 0 ..< 4 {
		ch := channels[ci]
		for s in 0 ..< 512 {
			rng_d := pw.pw_rng_seed(u64(3300000 + ci * 10000 + s))
			rng_4 := pw4.pw4_rng_seed(u64(3300000 + ci * 10000 + s))
			a, b, c, d, e := sample_perm5_donor(&rng_d)
			tid := 2 if (s & 1) == 0 else 5
			law := eval_task5(tid, a, b, c, d, e, &rng_d)
			mask := sample_mask5_donor(&rng_d, 20)
			y_obs := law & mask
			if tid == 5 { y_obs = y_obs ~ (mask & (~mask + 1)) }
			// 8 unobserved probe-pool bits + 4 strictly held-out test bits (disjoint!)
			rem := ~mask
			aud_m: u32 = 0
			for _ in 0 ..< 8 {
				lsb := rem & (~rem + 1)
				aud_m |= lsb
				rem &= rem - 1
			}
			held_m := (~mask) & ~aud_m

			act := pw.pw_compile_beam(y_obs, mask, pw.PW_BEAM_WIDTH, false, 0, tbl5_donor)
			prop, _ := pw.pw_compile_shadow_proposal(&act, y_obs, mask, u32(s), tbl5_donor)

			q1 := pw.pw_target_disagree_bit(act.tt, prop.challenger_tt, aud_m)
			ch_a001, rec_a001 := pw.pw_arbitrate_witness(&prop, y_obs, mask, law, q1, ch, true, true, &rng_d)
			ea_act := pw.pw_err32(act.tt, law, held_m)
			ea_ch  := pw.pw_err32(ch_a001, law, held_m)
			c3_a001_hits[ci] += u64(4 - ea_ch)
			if rec_a001.promoted != 0 && ea_ch > ea_act { c3_a001_fp[ci] += 1 }

			min_m := i32(2) if ch == pw.PW_WIT_INDEPENDENT else i32(3)
			out_v4 := pw4.pw4_arbitrate_pair_sprt(act.tt, prop.challenger_tt, aud_m, law, 4, ch, min_m, &rng_4)
			ev4 := pw.pw_err32(u32(out_v4.chosen_tt), law, held_m)
			c3_v4_hits[ci] += u64(4 - ev4)
			if out_v4.abstained { c3_v4_abst[ci] += 1 }
			if out_v4.promoted && ev4 > ea_act { c3_v4_fp[ci] += 1 }
		}
	}

	// ---- C4: Autonomous Wake-Sleep Macro Forge (64 worlds) ----
	c4_discovered, c4_exact_no, c4_exact_mined, c4_null_no, c4_null_mined: u64 = 0, 0, 0, 0, 0
	for s in 0 ..< 64 {
		rng := pw4.pw4_rng_seed(u64(4300000 + s))
		perm := [6]int{0, 1, 2, 3, 4, 5}
		for i := 5; i > 0; i -= 1 { j := pw4.pw4_rng_range(&rng, i + 1); perm[i], perm[j] = perm[j], perm[i] }
		a, b, c, d, e, f := pw4.PW4_PINS6[perm[0]], pw4.PW4_PINS6[perm[1]], pw4.PW4_PINS6[perm[2]],
		                    pw4.PW4_PINS6[perm[3]], pw4.PW4_PINS6[perm[4]], pw4.PW4_PINS6[perm[5]]
		hidden_macro := (a & b) | (~a & c)

		miner: pw4.PW4_Macro_Miner
		pw4.pw4_miner_reset(&miner)
		wb: u64 = 0
		wake_laws := [3]u64{hidden_macro ~ (d & e), hidden_macro & (d | f), hidden_macro | (e & f)}
		for wl in wake_laws {
			idx: [64]int; for i in 0 ..< 64 { idx[i] = i }
			for i := 63; i > 0; i -= 1 { j := pw4.pw4_rng_range(&rng, i + 1); idx[i], idx[j] = idx[j], idx[i] }
			om: u64 = 0; for i in 0 ..< 48 { om |= u64(1) << u64(idx[i]) }
			pw4.pw4_wake_harvest_task(&miner, wl & om, om, tbl4, &wb)
		}
		pw4.pw4_sleep_consolidate(&miner)
		for bi in 0 ..< miner.n_bank {
			if miner.bank[bi] == hidden_macro || miner.bank[bi] == ~hidden_macro { c4_discovered += 1; break }
		}
		for ti in 0 ..< 8 {
			env_law: u64
			switch ti & 3 {
			case 0: env_law = hidden_macro ~ (d & e)
			case 1: env_law = hidden_macro & (d | f)
			case 2: env_law = hidden_macro | (e & f)
			case 3: env_law = hidden_macro ~ (e | (d & f))
			}
			idx: [64]int; for i in 0 ..< 64 { idx[i] = i }
			for i := 63; i > 0; i -= 1 { j := pw4.pw4_rng_range(&rng, i + 1); idx[i], idx[j] = idx[j], idx[i] }
			om: u64 = 0; for i in 0 ..< 48 { om |= u64(1) << u64(idx[i]) }
			b0, b1: u64 = 0, 0
			t0, _ := pw4.pw4_beam6(env_law & om, om, nil, 0, tbl4, &b0)
			t1, _ := pw4.pw4_beam6(env_law & om, om, miner.bank[:miner.n_bank], miner.n_bank, tbl4, &b1)
			if t0 == env_law { c4_exact_no += 1 }
			if t1 == env_law { c4_exact_mined += 1 }
		}
		unrel := (d & e) ~ (b & f)
		om_n: u64 = 0x0FFF_FFFF_FFFF_0000
		b0, b1: u64 = 0, 0
		u0, _ := pw4.pw4_beam6(unrel & om_n, om_n, nil, 0, tbl4, &b0)
		u1, _ := pw4.pw4_beam6(unrel & om_n, om_n, miner.bank[:miner.n_bank], miner.n_bank, tbl4, &b1)
		if u0 == unrel { c4_null_no += 1 }
		if u1 == unrel { c4_null_mined += 1 }
	}

	// ---- C5: Adaptive-Horizon Online Archive (32 worlds x 3 regimes) ----
	st_d3, st_d5, st_d8: pw4.PW4_Online_Stats
	for s in 0 ..< 32 {
		pw4.pw4_run_online_world(u64(3500000 + s), 3, 0,  &st_d3)
		pw4.pw4_run_online_world(u64(3510000 + s), 5, 16, &st_d5)
		pw4.pw4_run_online_world(u64(3520000 + s), 8, 16, &st_d8)
	}

	// ---- C6 + C7D: Phase-Invariant Flip + Lag + Two-Stage Wide-32 + Wide-64 Bent (64 worlds) ----
	st_stream: pw4.PW4_Stream_Stats
	for s in 0 ..< 64 {
		pw4.pw4_run_phase_and_lag_world(u64(4600000 + s), &st_stream)
		pw4.pw4_run_wide32_world(u64(4700000 + s), tbl4, &st_stream)
		pw4.pw4_run_wide64_bent_world(u64(4800000 + s), tbl4, &st_stream)
	}

	// ---- C7A..C7C: Brand-New Unseen 6-Wire Stress Crucibles (128 worlds each!) ----
	N7 :: 128
	c7_neg2_ex, c7_neg2_hits, c7_neg2_beam_ex: u64 = 0, 0, 0
	c7_muxd_ex, c7_muxd_hits, c7_muxd_beam_ex: u64 = 0, 0, 0
	c7_bnt1_ex, c7_bnt1_hits, c7_bnt1_beam_ex: u64 = 0, 0, 0
	for s in 0 ..< N7 {
		rng := pw4.pw4_rng_seed(u64(4900000 + s))
		perm := [6]int{0, 1, 2, 3, 4, 5}
		for i := 5; i > 0; i -= 1 { j := pw4.pw4_rng_range(&rng, i + 1); perm[i], perm[j] = perm[j], perm[i] }
		a, b, c, d, e, f := pw4.PW4_PINS6[perm[0]], pw4.PW4_PINS6[perm[1]], pw4.PW4_PINS6[perm[2]],
		                    pw4.PW4_PINS6[perm[3]], pw4.PW4_PINS6[perm[4]], pw4.PW4_PINS6[perm[5]]
		idx: [64]int; for i in 0 ..< 64 { idx[i] = i }
		for i := 63; i > 0; i -= 1 { j := pw4.pw4_rng_range(&rng, i + 1); idx[i], idx[j] = idx[j], idx[i] }
		mask: u64 = 0; for i in 0 ..< 48 { mask |= u64(1) << u64(idx[i]) }
		unobs := ~mask

		// C7A: u6_neg2_and = (~(e&f)) & ((a^b)|(c&d))
		l1 := (~(e & f)) & ((a ~ b) | (c & d))
		bb1: u64 = 0
		tb1, _ := pw4.pw4_beam6(l1 & mask, mask, nil, 0, tbl4, &bb1)
		r1 := pw4.pw4_compile_6wire(l1 & mask, mask, tbl4)
		if tb1 == l1 { c7_neg2_beam_ex += 1 }
		if r1.tt == l1 { c7_neg2_ex += 1 }
		c7_neg2_hits += u64(16 - pw4.pw4_err64(r1.tt, l1, unobs))

		// C7B: u6_xor_mux_deep = (f & ((a&b)^(c&d))) | (~f & ((a|e)&(b^d)))
		l2 := (f & ((a & b) ~ (c & d))) | (~f & ((a | e) & (b ~ d)))
		bb2: u64 = 0
		tb2, _ := pw4.pw4_beam6(l2 & mask, mask, nil, 0, tbl4, &bb2)
		r2 := pw4.pw4_compile_6wire(l2 & mask, mask, tbl4)
		if tb2 == l2 { c7_muxd_beam_ex += 1 }
		if r2.tt == l2 { c7_muxd_ex += 1 }
		c7_muxd_hits += u64(16 - pw4.pw4_err64(r2.tt, l2, unobs))

		// C7C: u6_bent_noisy1 = ((a|b)^(c&d))^(e&f) with 1 random poisoned observed bit!
		l3 := ((a | b) ~ (c & d)) ~ (e & f)
		pbit := u64(1) << u64(idx[pw4.pw4_rng_range(&rng, 48)])
		y3 := (l3 & mask) ~ pbit
		bb3: u64 = 0
		tb3, _ := pw4.pw4_beam6(y3, mask, nil, 0, tbl4, &bb3)
		r3 := pw4.pw4_compile_6wire(y3, mask, tbl4)
		if tb3 == l3 { c7_bnt1_beam_ex += 1 }
		if r3.tt == l3 { c7_bnt1_ex += 1 }
		c7_bnt1_hits += u64(16 - pw4.pw4_err64(r3.tt, l3, unobs))
	}

	elapsed_ms := time.duration_milliseconds(time.since(t_start))

	root := pw4.pw4_fnv_init()
	for tid in 0 ..< 13 { root = pw4.pw4_fnv_u64(root, h5_v4[tid] | (e5_v4[tid] << 32)); root = pw4.pw4_fnv_u64(root, b5_v4[tid]) }
	for tid in 0 ..< 6  { root = pw4.pw4_fnv_u64(root, h6_v4[tid] | (e6_v4[tid] << 32)); root = pw4.pw4_fnv_u64(root, b6_v4[tid]) }
	root = pw4.pw4_fnv_u64(root, c4_discovered | (c4_exact_mined << 16))
	root = pw4.pw4_fnv_u64(root, st_d3.adap_ret_e32 ~ (st_d5.adap_ret_e32 << 16) ~ (st_d8.adap_ret_e32 << 32))
	root = pw4.pw4_fnv_u64(root, st_stream.v4_phase_hits ~ (st_stream.v4_lag_hits << 16) ~ (st_stream.wide32_mux_hits << 32))
	root = pw4.pw4_fnv_u64(root, c7_neg2_ex | (c7_muxd_ex << 16) | (c7_bnt1_ex << 32) | (st_stream.wide64_bent_hits << 48))

	sb5 := strings.builder_make(); defer strings.builder_destroy(&sb5)
	fmt.sbprintln(&sb5, "task,denom,a001_hits,a001_exact,a001_bill,mb12_hits,mb12_exact,v4_hits,v4_exact,v4_bill")
	for tid in 0 ..< 13 {
		fmt.sbprintfln(&sb5, "%s,%d,%d,%d,%d,%d,%d,%d,%d,%d",
			T5_NAMES[tid], N5 * 8, h5_a001[tid], e5_a001[tid], b5_a001[tid] / N5,
			h5_mb12[tid], e5_mb12[tid], h5_v4[tid], e5_v4[tid], b5_v4[tid] / N5)
	}
	write_file(fmt.tprintf("%s\\PW-A003-5WIRE.csv", out_dir), strings.to_string(sb5))

	sb6 := strings.builder_make(); defer strings.builder_destroy(&sb6)
	fmt.sbprintln(&sb6, "task,denom,beam_hits,beam_exact,beam_bill,v4_hits,v4_exact,v4_bill,v2_naive_ghost,v4_ghost,v4_rm2_exact")
	for tid in 0 ..< 6 {
		fmt.sbprintfln(&sb6, "%s,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d",
			T6_NAMES[tid], N6 * 16, h6_beam[tid], e6_beam[tid], b6_beam[tid] / N6,
			h6_v4[tid], e6_v4[tid], b6_v4[tid] / N6,
			v2_naive_ghost_cnt[tid], v4_ghost_cnt[tid], v4_rm2_exact_cnt[tid])
	}
	write_file(fmt.tprintf("%s\\PW-A003-6WIRE.csv", out_dir), strings.to_string(sb6))

	sb := strings.builder_make(); defer strings.builder_destroy(&sb)
	fmt.sbprintln(&sb, "{")
	fmt.sbprintln(&sb, "  \"attempt\": \"phantomwing-a003\",")
	fmt.sbprintfln(&sb, "  \"donor_core_bytes\": %d,", pw4.pw4_donor_core_bytes())
	fmt.sbprintfln(&sb, "  \"origin_root\": \"0x%016x\",", root)

	fmt.sbprintln(&sb, "  \"c2a_5wire\": {")
	for tid in 0 ..< 13 {
		cm := "," if tid < 12 else ""
		fmt.sbprintfln(&sb, "    \"%s\": {{\"denom\": %d, \"a001_hits\": %d, \"a001_exact\": %d, \"a001_bill\": %d, \"mb12_hits\": %d, \"mb12_exact\": %d, \"v4_hits\": %d, \"v4_exact\": %d, \"v4_bill\": %d}}%s",
			T5_NAMES[tid], N5 * 8, h5_a001[tid], e5_a001[tid], b5_a001[tid] / N5,
			h5_mb12[tid], e5_mb12[tid], h5_v4[tid], e5_v4[tid], b5_v4[tid] / N5, cm)
	}
	fmt.sbprintln(&sb, "  },")

	fmt.sbprintln(&sb, "  \"c1_c2b_6wire\": {")
	for tid in 0 ..< 6 {
		cm := "," if tid < 5 else ""
		fmt.sbprintfln(&sb, "    \"%s\": {{\"denom\": %d, \"beam_hits\": %d, \"beam_exact\": %d, \"beam_bill\": %d, \"v4_hits\": %d, \"v4_exact\": %d, \"v4_bill\": %d, \"v2_naive_ghost\": %d, \"v4_ghost\": %d, \"v4_rm2_exact\": %d}}%s",
			T6_NAMES[tid], N6 * 16, h6_beam[tid], e6_beam[tid], b6_beam[tid] / N6,
			h6_v4[tid], e6_v4[tid], b6_v4[tid] / N6,
			v2_naive_ghost_cnt[tid], v4_ghost_cnt[tid], v4_rm2_exact_cnt[tid], cm)
	}
	fmt.sbprintln(&sb, "  },")

	fmt.sbprintln(&sb, "  \"c3_witness\": {")
	ch_names := [4]string{"independent", "noisy_10", "shared_source", "closed"}
	for ci in 0 ..< 4 {
		cm := "," if ci < 3 else ""
		fmt.sbprintfln(&sb, "    \"%s\": {{\"a001_fp\": %d, \"v4_fp\": %d, \"a001_hits\": %d, \"v4_hits\": %d, \"v4_abst\": %d}}%s",
			ch_names[ci], c3_a001_fp[ci], c3_v4_fp[ci], c3_a001_hits[ci], c3_v4_hits[ci], c3_v4_abst[ci], cm)
	}
	fmt.sbprintln(&sb, "  },")

	fmt.sbprintfln(&sb, "  \"c4_autonomous_macros\": {{\"worlds\": 64, \"discovered\": %d, \"transfer_denom\": 512, \"exact_no_macro\": %d, \"exact_mined\": %d, \"null_no\": %d, \"null_mined\": %d}},",
		c4_discovered, c4_exact_no, c4_exact_mined, c4_null_no, c4_null_mined)

	fmt.sbprintln(&sb, "  \"c5_adaptive_archive\": {")
	fmt.sbprintfln(&sb, "    \"d3_abrupt\":  {{\"plain\": %d, \"recency\": %d, \"a001_ut\": %d, \"v4_adap\": %d}},", st_d3.plain_ret_e32, st_d3.rec_ret_e32, st_d3.a001_ut_ret_e32, st_d3.adap_ret_e32)
	fmt.sbprintfln(&sb, "    \"d5_drift16\": {{\"plain\": %d, \"recency\": %d, \"a001_ut\": %d, \"v4_adap\": %d}},", st_d5.plain_ret_e32, st_d5.rec_ret_e32, st_d5.a001_ut_ret_e32, st_d5.adap_ret_e32)
	fmt.sbprintfln(&sb, "    \"d8_drift16\": {{\"plain\": %d, \"recency\": %d, \"a001_ut\": %d, \"v4_adap\": %d}}",  st_d8.plain_ret_e32, st_d8.rec_ret_e32, st_d8.a001_ut_ret_e32, st_d8.adap_ret_e32)
	fmt.sbprintln(&sb, "  },")

	fmt.sbprintfln(&sb, "  \"c6_stream_and_wide32\": {{\"stream_denom\": %d, \"cum_phase_hits\": %d, \"v4_phase_hits\": %d, \"cum_lag_hits\": %d, \"v4_lag_hits\": %d, \"wide32_worlds\": %d, \"wide32_supp_ok\": %d, \"wide32_mux_hits\": %d, \"wide32_bent_hits\": %d, \"wide_eval_denom\": %d}},",
		st_stream.stream_denom, st_stream.cum_phase_hits, st_stream.v4_phase_hits,
		st_stream.cum_lag_hits, st_stream.v4_lag_hits,
		st_stream.wide32_worlds, st_stream.wide32_supp_ok,
		st_stream.wide32_mux_hits, st_stream.wide32_bent_hits, u64(64 * 64))

	fmt.sbprintfln(&sb, "  \"c7_unseen_stress\": {{\"worlds\": %d, \"u6_neg2_and\": {{\"beam_exact\": %d, \"v4_exact\": %d, \"v4_hits\": %d, \"denom\": %d}}, \"u6_xor_mux_deep\": {{\"beam_exact\": %d, \"v4_exact\": %d, \"v4_hits\": %d, \"denom\": %d}}, \"u6_bent_noisy1\": {{\"beam_exact\": %d, \"v4_exact\": %d, \"v4_hits\": %d, \"denom\": %d}}, \"u6_wide64_bent\": {{\"worlds\": %d, \"supp_ok\": %d, \"hits\": %d, \"denom\": %d}}}}",
		N7,
		c7_neg2_beam_ex, c7_neg2_ex, c7_neg2_hits, N7 * 16,
		c7_muxd_beam_ex, c7_muxd_ex, c7_muxd_hits, N7 * 16,
		c7_bnt1_beam_ex, c7_bnt1_ex, c7_bnt1_hits, N7 * 16,
		st_stream.wide64_worlds, st_stream.wide64_supp_ok, st_stream.wide64_bent_hits, u64(64 * 64))
	fmt.sbprintln(&sb, "}")
	write_file(fmt.tprintf("%s\\PW-A003-RECEIPT.json", out_dir), strings.to_string(sb))

	tsb := strings.builder_make(); defer strings.builder_destroy(&tsb)
	fmt.sbprintfln(&tsb, "{{\"attempt\": \"phantomwing-a003\", \"wall_ms\": %.2f}}", elapsed_ms)
	write_file(fmt.tprintf("%s\\PW-A003-TIMING.json", out_dir), strings.to_string(tsb))

	fmt.printfln("PW_A003_OK origin_root=0x%016x wall_ms=%.2f", root, elapsed_ms)
}
