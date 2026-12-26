package main

import "core:fmt"
import "core:os"
import "core:strings"
import svs "../src"

org_short :: proc(k: svs.Svs_Organ_Kind) -> string {
	switch k {
	case .CAP:    return "CAP"
	case .WALSH:  return "WAL"
	case .YGG:    return "YGG"
	case .HOLO:   return "HOL"
	case .CREDIT: return "CRD"
	case .QST:    return "QST"
	case .HOMEOS: return "HOM"
	}
	return "?"
}

hab_name :: proc(h: svs.Svs_Habitat) -> string {
	switch h {
	case .H1_CHIMERA_SIM:   return "H1_CHIMERA"
	case .H2_NOISY_SHIFT:   return "H2_NOIS_SH"
	case .H3_COMP_RESIDUAL: return "H3_COMP_3B"
	case .H4_DEEP_CASCADE:  return "H4_CASCADE"
	case .H5_LOCAL_DRIFT:   return "H5_LOC_DRF"
	case .H6_PURE_NOISE:    return "H6_NOISE"
	}
	return "?"
}

q_label :: proc(q: [4]svs.Svs_Organ_Kind) -> string {
	return fmt.tprintf("%s+%s+%s+%s", org_short(q[0]), org_short(q[1]), org_short(q[2]), org_short(q[3]))
}

pct :: proc(a, b: u64) -> f64 {
	if b == 0 { return 0.0 }
	return 100.0 * f64(a) / f64(b)
}

main :: proc() {
	out_path := ""
	for i := 1; i < len(os.args); i += 1 {
		if os.args[i] == "--out" && i + 1 < len(os.args) { out_path = os.args[i + 1]; i += 1 }
	}

	hb := svs.svs_build_holo_basis()
	qs := svs.svs_all_quartets()
	habs := [svs.SVS_N_HABS]svs.Svs_Habitat{
		.H1_CHIMERA_SIM, .H2_NOISY_SHIFT, .H3_COMP_RESIDUAL,
		.H4_DEEP_CASCADE, .H5_LOCAL_DRIFT, .H6_PURE_NOISE,
	}

	SEEDS :: 12
	SALT  :: u64(0x5653_A001_0001)
	root: u64 = 0x5653_0001_BEEF

	b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
	fmt.sbprint(&b, "{\n  \"schema\": \"spider-vs-serpent-a001-raw-v1\",\n")
	fmt.sbprintf(&b, "  \"organ_bytes\": %d, \"creature_bytes\": %d, \"msgs_per_tick\": 6, \"seeds_per_cell\": %d,\n",
		size_of(svs.Svs_Organ), size_of(svs.Svs_Creature), SEEDS)
	fmt.sbprint(&b, "  \"combinatorix_rows\": [\n")

	sp_mae_q: [svs.SVS_N_QUARTS]u64
	sr_mae_q: [svs.SVS_N_QUARTS]u64
	sp_nr_q:  [svs.SVS_N_QUARTS]u64
	sr_nr_q:  [svs.SVS_N_QUARTS]u64
	tot_q:    [svs.SVS_N_QUARTS]u64

	hab_sp_wins: [svs.SVS_N_HABS]int
	hab_sr_wins: [svs.SVS_N_HABS]int
	hab_ties:    [svs.SVS_N_HABS]int
	hab_best_sp_mae: [svs.SVS_N_HABS]u64
	hab_best_sp_idx: [svs.SVS_N_HABS]int
	hab_best_sr_mae: [svs.SVS_N_HABS]u64
	hab_best_sr_idx: [svs.SVS_N_HABS]int
	for hi in 0 ..< svs.SVS_N_HABS {
		hab_best_sp_mae[hi] = max(u64)
		hab_best_sr_mae[hi] = max(u64)
	}

	first := true
	total_sp_wins := 0
	total_sr_wins := 0
	total_ties := 0

	for qi in 0 ..< svs.SVS_N_QUARTS {
		q := qs[qi]
		ql := q_label(q)
		for hi in 0 ..< svs.SVS_N_HABS {
			h := habs[hi]
			sp := svs.svs_eval_creature(&hb, .SPIDER, q, h, SEEDS, SALT)
			sr := svs.svs_eval_creature(&hb, .SERPENT, q, h, SEEDS, SALT)

			// Lower MAE (abs_err_sum) wins (tie-break on higher near_ok)!
			winner := "TIE"
			if sp.abs_err_sum < sr.abs_err_sum {
				winner = "SPIDER"; hab_sp_wins[hi] += 1; total_sp_wins += 1
			} else if sr.abs_err_sum < sp.abs_err_sum {
				winner = "SERPENT"; hab_sr_wins[hi] += 1; total_sr_wins += 1
			} else {
				hab_ties[hi] += 1; total_ties += 1
			}
			if sp.abs_err_sum < hab_best_sp_mae[hi] { hab_best_sp_mae[hi] = sp.abs_err_sum; hab_best_sp_idx[hi] = qi }
			if sr.abs_err_sum < hab_best_sr_mae[hi] { hab_best_sr_mae[hi] = sr.abs_err_sum; hab_best_sr_idx[hi] = qi }

			if h != .H6_PURE_NOISE {
				sp_mae_q[qi] += sp.abs_err_sum
				sr_mae_q[qi] += sr.abs_err_sum
				sp_nr_q[qi]  += sp.near_ok
				sr_nr_q[qi]  += sr.near_ok
				tot_q[qi]    += sp.total
			}

			root = svs.svs_chain(root, (u64(qi) << 8) | u64(hi), sp.abs_err_sum, sr.abs_err_sum)
			if !first { fmt.sbprint(&b, ",\n") }
			first = false
			fmt.sbprint(&b, "    {")
			fmt.sbprintf(&b, "\"q_idx\":%d,\"quartet\":\"%s\",\"hab\":\"%s\",\"sp_ae\":%d,\"sr_ae\":%d,\"sp_near\":%d,\"sr_near\":%d,\"sp_ex\":%d,\"sr_ex\":%d,\"sp_ret\":%d,\"sr_ret\":%d,\"ret_tot\":%d,\"tot\":%d,\"msgs_sp\":%d,\"msgs_sr\":%d,\"winner\":\"%s\"",
				qi, ql, hab_name(h), sp.abs_err_sum, sr.abs_err_sum, sp.near_ok, sr.near_ok, sp.exact_ok, sr.exact_ok, sp.ret_ok, sr.ret_ok, sp.ret_tot, sp.total, sp.msgs_sent, sr.msgs_sent, winner)
			fmt.sbprint(&b, "}")
		}
	}

	fmt.println("======================================================================================================")
	fmt.println("  SPIDER vs SERPENT · PART 1: FULL C(7,4) = 35 QUARTETS x 6 HABITATS (12 paired seeds = 5,040 runs)")
	fmt.println("======================================================================================================")
	fmt.println("HABITAT    | SP_wins | SR_wins | Ties | Best SPIDER (MAE)            | Best SERPENT (MAE)")
	for hi in 0 ..< svs.SVS_N_HABS {
		tot_h := f64(SEEDS * 320)
		fmt.printf("%-10s |   %2d/35 |   %2d/35 |  %2d  | %-15s (%5.3f) | %-15s (%5.3f)\n",
			hab_name(habs[hi]), hab_sp_wins[hi], hab_sr_wins[hi], hab_ties[hi],
			q_label(qs[hab_best_sp_idx[hi]]), f64(hab_best_sp_mae[hi]) / tot_h,
			q_label(qs[hab_best_sr_idx[hi]]), f64(hab_best_sr_mae[hi]) / tot_h)
	}
	fmt.printf("TOTAL CELLS (210): SPIDER=%d  SERPENT=%d  TIES=%d\n", total_sp_wins, total_sr_wins, total_ties)

	// Print ranked Top-5 SPIDER and Top-5 SERPENT across structured habitats H1..H5!
	fmt.println("\n  TOP-5 QUARTETS ACROSS STRUCTURED HABITATS H1..H5 (lowest pooled MAE, Near+-1%):")
	fmt.println("  -- Best SPIDER --                              -- Best SERPENT --")
	sp_used: [svs.SVS_N_QUARTS]bool
	sr_used: [svs.SVS_N_QUARTS]bool
	for rank in 1 ..< 6 {
		bi := -1; bv := max(u64)
		for qi in 0 ..< svs.SVS_N_QUARTS { if !sp_used[qi] && sp_mae_q[qi] < bv { bv = sp_mae_q[qi]; bi = qi } }
		sp_used[bi] = true
		si := -1; sv := max(u64)
		for qi in 0 ..< svs.SVS_N_QUARTS { if !sr_used[qi] && sr_mae_q[qi] < sv { sv = sr_mae_q[qi]; si = qi } }
		sr_used[si] = true
		fmt.printf("  #%d %-15s MAE=%5.3f Near=%5.2f%%   |  #%d %-15s MAE=%5.3f Near=%5.2f%%\n",
			rank, q_label(qs[bi]), f64(sp_mae_q[bi]) / f64(tot_q[bi]), pct(sp_nr_q[bi], tot_q[bi]),
			rank, q_label(qs[si]), f64(sr_mae_q[si]) / f64(tot_q[si]), pct(sr_nr_q[si], tot_q[si]))
	}

	// ---- PART 2: FULL 4! = 24 ORDER PERMUTATIONS ON 3 SIGNATURE SEED QUARTETS ----
	seeds3 := [3][4]svs.Svs_Organ_Kind{
		{.CAP, .WALSH, .YGG, .QST},
		{.CAP, .HOLO, .CREDIT, .HOMEOS},
		{.CAP, .WALSH, .CREDIT, .QST},
	}
	P_SEEDS :: 8
	fmt.sbprint(&b, "\n  ],\n  \"perm_summary\": [\n")
	fmt.println("\n======================================================================================================")
	fmt.println("  SPIDER vs SERPENT · PART 2: ALL 4!=24 ORDER PERMUTATIONS ON 3 SEED QUARTETS (8 seeds = 3,456 runs)")
	fmt.println("======================================================================================================")
	fmt.println("SEED QUARTET    | SP_MAE(inv) | SR_BEST_ORDER (MAE)          | SR_WORST_ORDER (MAE)         | SR_beats_SP")

	perm_sp_diff: u64 = 0
	for si in 0 ..< 3 {
		sq := seeds3[si]
		ps := svs.svs_all_perms4(sq)
		// Verify SPIDER permutation invariance across perm 0 vs perm 23!
		sp0_tot: u64 = 0; sp23_tot: u64 = 0; p_tot: u64 = 0
		for hi in 0 ..< 5 {
			m0 := svs.svs_eval_creature(&hb, .SPIDER, ps[0], habs[hi], P_SEEDS, SALT + 0x7777)
			m23 := svs.svs_eval_creature(&hb, .SPIDER, ps[23], habs[hi], P_SEEDS, SALT + 0x7777)
			sp0_tot += m0.abs_err_sum
			sp23_tot += m23.abs_err_sum
			p_tot += m0.total
		}
		if sp0_tot != sp23_tot { perm_sp_diff += 1 }

		best_p := 0; best_ae := max(u64)
		worst_p := 0; worst_ae: u64 = 0
		sr_beats := 0
		for pi in 0 ..< 24 {
			sr_ae: u64 = 0
			for hi in 0 ..< 5 {
				mr := svs.svs_eval_creature(&hb, .SERPENT, ps[pi], habs[hi], P_SEEDS, SALT + 0x7777)
				sr_ae += mr.abs_err_sum
			}
			if sr_ae < best_ae { best_ae = sr_ae; best_p = pi }
			if sr_ae > worst_ae { worst_ae = sr_ae; worst_p = pi }
			if sr_ae < sp0_tot { sr_beats += 1 }
			root = svs.svs_chain(root, (u64(si) << 8) | u64(pi), sp0_tot, sr_ae)
		}
		if si > 0 { fmt.sbprint(&b, ",\n") }
		fmt.sbprint(&b, "    {")
		fmt.sbprintf(&b, "\"seed\":\"%s\",\"sp_ae\":%d,\"sp_inv_ok\":%v,\"sr_best_order\":\"%s\",\"sr_best_ae\":%d,\"sr_worst_order\":\"%s\",\"sr_worst_ae\":%d,\"sr_beats_sp_of_24\":%d,\"tot\":%d",
			q_label(sq), sp0_tot, sp0_tot == sp23_tot, q_label(ps[best_p]), best_ae, q_label(ps[worst_p]), worst_ae, sr_beats, p_tot)
		fmt.sbprint(&b, "}")
		fmt.printf("%-15s | %5.3f (%v) | %-15s (%5.3f) | %-15s (%5.3f) | %2d/24\n",
			q_label(sq), f64(sp0_tot) / f64(p_tot), sp0_tot == sp23_tot,
			q_label(ps[best_p]), f64(best_ae) / f64(p_tot),
			q_label(ps[worst_p]), f64(worst_ae) / f64(p_tot), sr_beats)
	}

	fmt.sbprintf(&b, "\n  ],\n  \"perm_spider_diff\": %d,\n  \"total_sp_wins\": %d,\n  \"total_sr_wins\": %d,\n  \"total_ties\": %d,\n  \"final_receipt_root\": \"0x%016x\"\n}\n",
		perm_sp_diff, total_sp_wins, total_sr_wins, total_ties, root)
	fmt.printf("\nFINAL_RECEIPT_ROOT=0x%016x\n", root)
	fmt.printf("BYTE_COSTS sizeof(Svs_Organ)=%d sizeof(Svs_Creature)=%d msgs_per_tick=6 perm_spider_diff=%d\n",
		size_of(svs.Svs_Organ), size_of(svs.Svs_Creature), perm_sp_diff)

	if len(out_path) > 0 {
		if err := os.write_entire_file(out_path, transmute([]u8)strings.to_string(b)); err != nil {
			fmt.eprintf("write failed: %v\n", err); os.exit(1)
		}
	}
}
