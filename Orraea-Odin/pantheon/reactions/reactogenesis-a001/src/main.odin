package reactogenesis

// ============================================================================
// PANTHEON · REACTOGENESIS-a001 · Main Runner & Fixture Exporter
// ============================================================================

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import nm "../../../../nemesis/src"

verdict_name :: proc(v: nm.Verdict) -> string {
	switch v {
	case .DEFEATED:      return "DEFEATED"
	case .UNDEFEATED:    return "UNDEFEATED"
	case .NOT_CONFIRMED: return "NOT_CONFIRMED"
	case .REFUSED:       return "REFUSED"
	}
	return "UNKNOWN"
}

export_replay_fixtures :: proc(
	out_path: string,
	recs: ^[RG_NUM_REACTIONS]RG_Receipt_64,
	c2d: ^RG_Census_2D,
	r1_prog: React_Program,
) {
	_ = c2d
	sb: strings.Builder; strings.builder_init(&sb); defer strings.builder_destroy(&sb)
	strings.write_string(&sb, "{\n  \"campaign\": \"pantheon-reactogenesis-a001\",\n  \"fixtures\": [\n")
	dummy_led: Donor_Call_Ledger
	for rxi in 0 ..< RG_NUM_REACTIONS {
		rx := RG_Reaction_Id(rxi)
		rec := &recs[rxi]
		// Rebuild block 0 of FINAL deterministically and export episode 0 trace for independent Python step-by-step replay!
		fblk := rg_build_part_blocks(rx, .FINAL, 1, &dummy_led, r1_prog, false)
		defer delete(fblk)
		p, _ := rg_decode(rec.champ_code)
		s_cur: i8 = 0
		ep0_r0: i64 = 0
		ep0_2d: i64 = 0
		a0 := transmute([RG_SIDE]i8)fblk[0].a[0]
		_ = a0
		fmt.sbprintf(&sb, "    {{\"rx_id\": %d, \"name\": \"%s\", \"is_quad\": %v, \"champ_code\": \"%012x\", \"champ_expr\": \"%s\", \"verdict\": \"%s\", \"se_sum\": %d, \"se_sum_sq\": %d, \"a\": [",
			rxi, RG_REACTION_NAMES[rxi], fblk[0].is_quad, rec.champ_code, rg_format_program_2d(rec.champ_code), verdict_name(rec.verdict), rec.se_sum, rec.se_sum_sq)
		for t in 0 ..< RG_TICKS {
			aa := transmute([RG_SIDE]i8)fblk[0].a[t]
			fmt.sbprintf(&sb, "%d%s", aa[0], "," if t < RG_TICKS - 1 else "")
		}
		strings.write_string(&sb, "], \"b\": [")
		for t in 0 ..< RG_TICKS {
			bb := transmute([RG_SIDE]i8)fblk[0].b[t]
			fmt.sbprintf(&sb, "%d%s", bb[0], "," if t < RG_TICKS - 1 else "")
		}
		strings.write_string(&sb, "], \"s_trace\": [")
		for t in 0 ..< RG_TICKS {
			aa := transmute([RG_SIDE]i8)fblk[0].a[t]
			bb := transmute([RG_SIDE]i8)fblk[0].b[t]
			s_cur = rg_eval_step_scalar(p, s_cur, aa[0], bb[0])
			act := rg_action_of(s_cur, fblk[0].is_quad)
			ep0_2d += i64(fblk[0].gain[t][act][0])
			ep0_r0 += i64(fblk[0].gain[t][fblk[0].r0_act[t][0]][0])
			fmt.sbprintf(&sb, "%d%s", s_cur, "," if t < RG_TICKS - 1 else "")
		}
		fmt.sbprintf(&sb, "], \"ep0_r0\": %d, \"ep0_2d\": %d, \"g0\": [", ep0_r0, ep0_2d)
		for t in 0 ..< RG_TICKS { fmt.sbprintf(&sb, "%d%s", fblk[0].gain[t][0][0], "," if t < RG_TICKS - 1 else "") }
		strings.write_string(&sb, "], \"g1\": [")
		for t in 0 ..< RG_TICKS { fmt.sbprintf(&sb, "%d%s", fblk[0].gain[t][1][0], "," if t < RG_TICKS - 1 else "") }
		strings.write_string(&sb, "], \"g2\": [")
		for t in 0 ..< RG_TICKS { fmt.sbprintf(&sb, "%d%s", fblk[0].gain[t][2][0], "," if t < RG_TICKS - 1 else "") }
		strings.write_string(&sb, "], \"g3\": [")
		for t in 0 ..< RG_TICKS { fmt.sbprintf(&sb, "%d%s", fblk[0].gain[t][3][0], "," if t < RG_TICKS - 1 else "") }
		fmt.sbprintf(&sb, "]}}%s\n", "," if rxi < RG_NUM_REACTIONS - 1 else "")
	}
	strings.write_string(&sb, "  ]\n}\n")
	_ = os.write_entire_file(out_path, transmute([]u8)strings.to_string(sb))
}

main :: proc() {
	out_dir := "C:/orraea-odin-target/pantheon/runs/reactogenesis-a001"
	max_steps := 3
	n_search := 2  // 64 episodes per reaction on SEARCH
	n_choice := 4  // 128 episodes per reaction on CHOICE
	n_final  := 16 // 512 blind episodes per reaction on FINAL (81,920 ticks!)

	for arg in os.args[1:] {
		if strings.has_prefix(arg, "--out=") { out_dir = arg[len("--out="):] }
		else if strings.has_prefix(arg, "--steps=") {
			if v, ok := strconv.parse_int(arg[len("--steps="):]); ok && v >= 1 && v <= 3 { max_steps = v }
		} else if strings.has_prefix(arg, "--finals=") {
			if v, ok := strconv.parse_int(arg[len("--finals="):]); ok && v >= 1 { n_final = v }
		}
	}

	t0 := time.now()
	ledger: Donor_Call_Ledger

	fmt.printf("==========================================================================\n")
	fmt.printf("PANTHEON · REACTOGENESIS-a001 (Live NEMESIS x 14 Frozen Lab Organs)\n")
	fmt.printf("==========================================================================\n")

	// 1. Build BOTH exact NEMESIS censuses in parallel on 8 threads!
	tc0 := time.now()
	c1d := rg_take_census_1d_native(max_steps, &ledger)
	defer delete(c1d.codes)
	c2d := rg_take_census_2d(max_steps, &ledger)
	defer delete(c2d.codes)
	census_ms := i64(time.duration_milliseconds(time.since(tc0)))
	fmt.printf("[CENSUS] Done %d ms | 1D-Native: %d walked -> %d machines | 2D-Reaction (s,a,b): %d/%d/%d walked -> %d unique laws\n",
		census_ms, c1d.walked, len(c1d.codes), c2d.walked[1], c2d.walked[2], c2d.walked[3], len(c2d.codes))

	// 2. Run RX0..RX6 first, then freeze RX1 winner R1* into Composite Organ O_WC for RX7 Recursive Organogenesis!
	recs: [RG_NUM_REACTIONS]RG_Receipt_64
	exprs_2d: [RG_NUM_REACTIONS]string
	exprs_1d: [RG_NUM_REACTIONS]string
	chain_root := u64(0x5247_524F_4F54_0001)
	r1_prog: React_Program

	// Also track RX7 3-organ depth ablation: Depth-0 (R1_0 -> R2_0), Depth-1 (R1* -> R2_0), Depth-2 (R1* -> R2*)!
	rx7_depth0_final: i64 = 0
	rx7_depth1_final: i64 = 0
	rx7_depth2_final: i64 = 0
	rx7_d2_beats_d0 := false
	rx7_d2_beats_d1 := false

	for rxi in 0 ..< RG_NUM_REACTIONS {
		rx := RG_Reaction_Id(rxi)
		th0 := time.now()
		sb := rg_build_part_blocks(rx, .SEARCH, n_search, &ledger, r1_prog, false); defer delete(sb)
		cb := rg_build_part_blocks(rx, .CHOICE, n_choice, &ledger, r1_prog, false); defer delete(cb)
		fb := rg_build_part_blocks(rx, .FINAL,  n_final,  &ledger, r1_prog, false); defer delete(fb)

		recs[rxi] = rg_run_hunt(rx, &c2d, &c1d, sb, cb, fb, chain_root, &ledger)
		chain_root = recs[rxi].root
		exprs_2d[rxi] = rg_format_program_2d(recs[rxi].champ_code)
		exprs_1d[rxi] = rg_format_program_1d(recs[rxi].champ_1d_code)

		if rx == .RX1_WALSHVEIL_CAP {
			r1_prog, _ = rg_decode(recs[rxi].champ_code)
		}
		if rx == .RX7_RECURSIVE_ORGAN {
			// Compute Depth-0 (static R1_0 -> R2_0) on EXACT same FINAL seeds!
			fb_d0 := rg_build_part_blocks(rx, .FINAL, n_final, &ledger, r1_prog, true); defer delete(fb_d0)
			n_eps := n_final * RG_SIDE
			ep_d0 := make([]i32, n_eps); defer delete(ep_d0)
			ep_d1 := make([]i32, n_eps); defer delete(ep_d1)
			ep_d2 := make([]i32, n_eps); defer delete(ep_d2)
			rx7_depth0_final = rg_play_r0(fb_d0, ep_d0)
			rx7_depth1_final = rg_play_r0(fb, ep_d1)
			b := new(RG_Bench); defer free(b); rg_bench_init(b)
			p2, _ := rg_decode(recs[rxi].champ_code)
			rx7_depth2_final = rg_play_2d(b, p2, fb, ep_d2)
			rx7_d2_beats_d0 = nm.clearly_better(ep_d2, ep_d0)
			rx7_d2_beats_d1 = nm.clearly_better(ep_d2, ep_d1)
		}

		hm := i64(time.duration_milliseconds(time.since(th0)))
		r := &recs[rxi]
		fmt.printf("  %-32s | R0=%7d | 1D=%7d (%-13s) | 2D=%7d (%-13s) | %4d ms | R*=%s\n",
			RG_REACTION_NAMES[rxi], r.final_r0, r.final_1d, verdict_name(r.verdict_1d),
			r.final_2d, verdict_name(r.verdict), hm, exprs_2d[rxi])
	}

	fmt.printf("\n[RECURSIVE ORGANOGENESIS] Depth-0 (Static R1_0->R2_0)=%d | Depth-1 (R1*->R2_0)=%d | Depth-2 (R1*->R2*)=%d | D2>D0(3SE)=%v | D2>D1(3SE)=%v\n",
		rx7_depth0_final, rx7_depth1_final, rx7_depth2_final, rx7_d2_beats_d0, rx7_d2_beats_d1)

	// 3. Live CbWA Crystal Seal & Reconstitution of ALL discovered Reaction Laws!
	ctbl := RG_Crystal_Table{magic = RG_MAGIC, count = RG_NUM_REACTIONS}
	for i in 0 ..< RG_NUM_REACTIONS {
		ctbl.codes[i] = recs[i].champ_code
		ctbl.verdicts[i] = u8(recs[i].verdict)
		ctbl.finals[i] = recs[i].final_2d
		ctbl.r0_vals[i] = recs[i].final_r0
	}
	cbwa_ok, _, cbwa_bytes := rg_cbwa_seal_and_verify(&ctbl, &ledger)
	total_ms := i64(time.duration_milliseconds(time.since(t0)))
	fmt.printf("[CBWA-V2] Sealed & reconstituted crystallized reaction table: ok=%v bytes=%d | TOTAL=%d ms | ROOT=%016x\n",
		cbwa_ok, cbwa_bytes, total_ms, chain_root)

	// 4. Write machine-readable JSON results + Python replay fixtures!
	{
		sb: strings.Builder; strings.builder_init(&sb); defer strings.builder_destroy(&sb)
		fmt.sbprintf(&sb, "{{\n  \"campaign\": \"pantheon-reactogenesis-a001\",\n  \"max_steps\": %d,\n  \"episodes_search\": %d,\n  \"episodes_choice\": %d,\n  \"episodes_final\": %d,\n  \"ticks_per_episode\": %d,\n  \"census_ms\": %d,\n  \"total_ms\": %d,\n  \"final_chain_root\": \"%016x\",\n  \"census_1d_walked\": %d,\n  \"census_1d_machines\": %d,\n  \"census_2d_walked\": [%d, %d, %d],\n  \"census_2d_unique\": [%d, %d, %d],\n  \"census_2d_total_unique\": %d,\n  \"cbwa_crystal_ok\": %v,\n  \"cbwa_crystal_bytes\": %d,\n  \"recursive_organogenesis\": {{\"depth0_static\": %d, \"depth1_r1_only\": %d, \"depth2_recursive\": %d, \"d2_beats_d0_3se\": %v, \"d2_beats_d1_3se\": %v}},\n",
			max_steps, n_search * RG_SIDE, n_choice * RG_SIDE, n_final * RG_SIDE, RG_TICKS,
			census_ms, total_ms, chain_root, c1d.walked, len(c1d.codes),
			c2d.walked[1], c2d.walked[2], c2d.walked[3],
			c2d.unique[1], c2d.unique[2], c2d.unique[3], len(c2d.codes),
			cbwa_ok, cbwa_bytes,
			rx7_depth0_final, rx7_depth1_final, rx7_depth2_final, rx7_d2_beats_d0, rx7_d2_beats_d1)
		fmt.sbprintf(&sb, "  \"donor_calls\": {{\"nemesis_ops\": %d, \"walshveil_fwht\": %d, \"cap_frozen_ops\": %d, \"kintsugi_fano_ops\": %d, \"palindromia_ops\": %d, \"qst_v3_steps\": %d, \"jester_v2_probes\": %d, \"synapto_ops\": %d, \"janus_ops\": %d, \"glasswing_cusum\": %d, \"axon_tile_ops\": %d, \"dendrite_axon_ops\": %d, \"credit_clamps\": %d, \"cbwa_v2_calls\": %d}},\n",
			ledger.nemesis_ops, ledger.walshveil_fwht, ledger.cap_frozen_ops, ledger.kintsugi_fano_ops,
			ledger.palindromia_ops, ledger.qst_v3_steps, ledger.jester_v2_probes, ledger.synapto_ops,
			ledger.janus_ops, ledger.glasswing_cusum, ledger.axon_tile_ops, ledger.dendrite_axon_ops,
			ledger.credit_clamps, ledger.cbwa_v2_calls)
		strings.write_string(&sb, "  \"hunts\": [\n")
		for i in 0 ..< RG_NUM_REACTIONS {
			r := &recs[i]
			fmt.sbprintf(&sb, "    {{\"rx_id\": %d, \"name\": \"%s\", \"verdict\": \"%s\", \"verdict_1d\": \"%s\", \"final_r0\": %d, \"final_1d\": %d, \"final_2d\": %d, \"delta_2d_vs_r0\": %d, \"se_sum\": %d, \"se_sum_sq\": %d, \"rivals_beating\": %d, \"champ_code\": \"%012x\", \"champ_expr\": \"%s\", \"champ_1d_code\": \"%016x\", \"champ_1d_expr\": \"%s\", \"root\": \"%016x\"}}%s\n",
				i, RG_REACTION_NAMES[i], verdict_name(r.verdict), verdict_name(r.verdict_1d),
				r.final_r0, r.final_1d, r.final_2d, r.final_2d - r.final_r0,
				r.se_sum, r.se_sum_sq, r.rivals_beating,
				r.champ_code, exprs_2d[i], r.champ_1d_code, exprs_1d[i], r.root,
				"," if i < RG_NUM_REACTIONS - 1 else "")
		}
		strings.write_string(&sb, "  ]\n}\n")
		_ = os.write_entire_file(fmt.tprintf("%s/reactogenesis_results.json", out_dir), transmute([]u8)strings.to_string(sb))
	}
	export_replay_fixtures(fmt.tprintf("%s/reactogenesis_fixtures.json", out_dir), &recs, &c2d, r1_prog)
}
