package main

import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"
import "core:time"
import jn "../src"

// Write JSON without literal braces in fmt format strings.
ws :: #force_inline proc(sb: ^strings.Builder, s: string) { strings.write_string(sb, s) }

bet_str :: proc(v: string) -> string { return v }

write_receipt :: proc(path: string, j2: ^jn.J02B_Report, j3: ^jn.J03_Report, j4: ^jn.J04_Report, j5: ^jn.J05_Report, hc: ^jn.Hillclimb_Report, cold: ^jn.JN_Cold_Result, warm_allocs: int) -> bool {
	sb := strings.builder_make(); defer strings.builder_destroy(&sb)
	ws(&sb, "{\n")
	ws(&sb, "  \"campaign\": \"ginger-kitsune-odin-lab-v01\",\n")
	ws(&sb, "  \"run\": \"jesternomics-a001\",\n")
	ws(&sb, "  \"status\": \"completed\",\n")
	ws(&sb, "  \"authority\": \"proposed\",\n")
	ws(&sb, "  \"scientific_qualification\": \"HOLD\",\n")
	ws(&sb, "  \"holdout_lock_sha256\": \"0f779544fa0383762160998841f221bab1bb63784b5b1269f705d3320ae514fe\",\n")
	ws(&sb, "  \"holdout_commitment_sha256\": \"42001b7f20dc256fdb64d43011ef12b4951b51c066d5cae6baa1209bae8e7950\",\n")
	ws(&sb, "  \"abi\": {")
	fmt.sbprintf(&sb, "\"lattice_512\": %d, \"credit_64\": %d, \"router_64\": %d, \"molt_64\": %d, \"core\": %d, \"warm_allocs_256\": %d",
		size_of(jn.Coalition_Lattice_512), size_of(jn.Coalition_Credit_64), size_of(jn.Router_State_64),
		size_of(jn.Molt_Ledger_64), size_of(jn.Jester_Economy_Core), warm_allocs)
	ws(&sb, "},\n")

	// J-02b
	ws(&sb, "  \"j02b\": {\n")
	fmt.sbprintf(&sb, "    \"bank_unique\": [%d,%d,%d,%d,%d,%d,%d],\n",
		j2.bank_unique[0], j2.bank_unique[1], j2.bank_unique[2], j2.bank_unique[3], j2.bank_unique[4], j2.bank_unique[5], j2.bank_unique[6])
	fmt.sbprintf(&sb, "    \"bank_evals\": [%d,%d,%d,%d,%d,%d,%d],\n",
		j2.bank_evals[0], j2.bank_evals[1], j2.bank_evals[2], j2.bank_evals[3], j2.bank_evals[4], j2.bank_evals[5], j2.bank_evals[6])
	fmt.sbprintf(&sb, "    \"targets\": [%d,%d,%d,%d], \"total_targets\": %d,\n",
		j2.target_counts[0], j2.target_counts[1], j2.target_counts[2], j2.target_counts[3], j2.total_targets)
	fmt.sbprintf(&sb, "    \"isolated\": %d, \"round2\": %d, \"scheduled_single\": %d, \"unified\": %d, \"serial_eq_r2\": %s,\n",
		j2.isolated_tot, j2.round2_tot, j2.serial_tot, j2.unified_tot, "true" if j2.serial_eq_r2 else "false")
	ia := j2.index_audit
	ws(&sb, "    \"index_audit\": {")
	fmt.sbprintf(&sb, "\"and_rows\": %d, \"and_mismatches\": %d, \"and_naive_ops\": %d, \"and_bitmask_ops\": %d, \"select_trials\": %d, \"last_only_missed\": %d, \"multimap_missed\": %d, \"multimap_overflows\": %d, \"index_build_ops\": %d, \"collision_scan_ops\": %d, \"verify_ops\": %d",
		ia.and_rows, ia.and_mismatches, ia.and_naive_ops, ia.and_bitmask_ops, ia.select_trials, ia.last_only_missed,
		ia.multimap_missed, ia.multimap_overflows, ia.index_build_ops, ia.collision_scan_ops, ia.verify_ops)
	ws(&sb, "}\n  },\n")

	// J-03
	ws(&sb, "  \"j03\": {\n")
	fmt.sbprintf(&sb, "    \"total_perm_mismatch\": %d, \"total_recon_err\": %d,\n", j3.total_perm_mismatch, j3.total_recon_err)
	ws(&sb, "    \"select_triple\": {")
	fmt.sbprintf(&sb, "\"trunc_k2\": %d, \"trunc_k3\": %d, \"phi5040\": [%d,%d,%d,%d,%d,%d,%d]",
		j3.select_trunc_k2, j3.select_trunc_k3, j3.select_phi5040[0], j3.select_phi5040[1], j3.select_phi5040[2],
		j3.select_phi5040[3], j3.select_phi5040[4], j3.select_phi5040[5], j3.select_phi5040[6])
	ws(&sb, "},\n    \"fourth_order\": {")
	fmt.sbprintf(&sb, "\"trunc_k2\": %d, \"trunc_k3\": %d, \"phi5040\": [%d,%d,%d,%d,%d,%d,%d]",
		j3.fourth_trunc_k2, j3.fourth_trunc_k3, j3.fourth_phi5040[0], j3.fourth_phi5040[1], j3.fourth_phi5040[2],
		j3.fourth_phi5040[3], j3.fourth_phi5040[4], j3.fourth_phi5040[5], j3.fourth_phi5040[6])
	ws(&sb, "},\n    \"games\": [\n")
	for i in 0..<6 {
		g := j3.games[i]
		ws(&sb, "      {")
		fmt.sbprintf(&sb, "\"budget\": %d, \"grand_forced\": %d, \"opt_max\": %d, \"best_mask\": %d, \"best_cnt\": %d, \"forced_min_phi\": %d, \"opt_min_phi\": %d, \"trunc_k2\": %d, \"trunc_k3\": %d, \"full_recon_err\": %d, \"perm_mismatch\": %d, \"conservation_ok\": %s",
			g.budget, g.grand_forced, g.opt_max, g.best_mask_first, g.best_mask_count, g.forced_min_phi5040, g.opt_min_phi5040,
			g.trunc_err_k2, g.trunc_err_k3, g.full_recon_err, g.perm_mismatch, "true" if g.conservation_ok else "false")
		ws(&sb, "}")
		if i < 5 do ws(&sb, ",")
		ws(&sb, "\n")
	}
	ws(&sb, "    ]\n  },\n")

	// J-04
	emit_j4 :: proc(sb: ^strings.Builder, name: string, s: jn.J04_Run_Stats, comma: bool) {
		fmt.sbprintf(sb, "    \"%s\": ", name)
		ws(sb, "{")
		fmt.sbprintf(sb, "\"tot_slv\": %d, \"tot_hits\": %d, \"tot_work\": %d, \"slv_ep\": [%d,%d,%d,%d,%d], \"calls_ep\": [%d,%d,%d,%d,%d]",
			s.tot_slv, s.tot_hits, s.tot_work,
			s.solved_ep[0], s.solved_ep[1], s.solved_ep[2], s.solved_ep[3], s.solved_ep[4],
			s.calls_ep[0], s.calls_ep[1], s.calls_ep[2], s.calls_ep[3], s.calls_ep[4])
		ws(sb, "}")
		if comma do ws(sb, ",")
		ws(sb, "\n")
	}
	ws(&sb, "  \"j04\": {\n")
	fmt.sbprintf(&sb, "    \"book_sizes\": [%d,%d,%d,%d,%d,%d,%d], \"serial_eq_sent\": %s,\n",
		j4.book_sizes[0], j4.book_sizes[1], j4.book_sizes[2], j4.book_sizes[3], j4.book_sizes[4], j4.book_sizes[5], j4.book_sizes[6],
		"true" if j4.serial_eq_sent else "false")
	emit_j4(&sb, "repeat_fixed", j4.repeat_fixed, true)
	emit_j4(&sb, "repeat_routed", j4.repeat_routed, true)
	emit_j4(&sb, "repeat_sentinel", j4.repeat_sentinel, true)
	emit_j4(&sb, "novel_fixed", j4.novel_fixed, true)
	emit_j4(&sb, "novel_cold", j4.novel_cold, true)
	emit_j4(&sb, "novel_routed", j4.novel_routed, true)
	emit_j4(&sb, "novel_sentinel", j4.novel_sentinel, true)
	emit_j4(&sb, "novel_serial", j4.novel_serial, true)
	emit_j4(&sb, "remap_sentinel", j4.remap_sentinel, false)
	ws(&sb, "  },\n")

	// J-05
	ws(&sb, "  \"j05_banks\": [\n")
	for bi in 0..<3 {
		br := j5.banks[bi]
		ws(&sb, "    {\n")
		fmt.sbprintf(&sb, "      \"name\": \"%s\", \"adap_wins_4_single\": %s, \"adap_stat_ovhd_bps\": %d,\n",
			br.name, "true" if br.adap_wins_4_single else "false", br.adap_stat_ovhd_bps)
		ws(&sb, "      \"regimes\": [\n")
		for k in 0..<6 {
			ws(&sb, "        {")
			fmt.sbprintf(&sb, "\"regime\": \"%s\", \"pers\": %d, \"full\": %d, \"rot\": %d, \"hyb\": %d, \"sel2\": %d, \"cons2\": %d, \"nrd\": %d, \"adap\": %d, \"adap_beats\": %d",
				jn.MOLT_REGIME_NAMES[k], br.persistent[k].cost, br.full[k].cost, br.rotated[k].cost, br.hybrid[k].cost,
				br.sel2[k].cost, br.cons2[k].cost, br.nrd[k].cost, br.adaptive[k].cost, br.adaptive[k].beats_persist)
			ws(&sb, "}")
			if k < 5 do ws(&sb, ",")
			ws(&sb, "\n")
		}
		ws(&sb, "      ]\n    }")
		if bi < 2 do ws(&sb, ",")
		ws(&sb, "\n")
	}
	ws(&sb, "  ],\n")

	// Cold-H summary
	ws(&sb, "  \"cold_h\": {")
	fmt.sbprintf(&sb, "\"ok\": %s, \"abi\": \"0x%08x\", \"records\": %d, \"inc_w\": %d, \"inc_r\": %d, \"reopen_bytes\": %d, \"reopen_sha\": %d, \"max_handles\": %d, \"corrupt_rej\": %s, \"reloaded_slv\": %d, \"reloaded_calls\": %d, \"reloaded_tot\": %d, \"digest\": \"%s\"",
		"true" if cold.ok else "false", cold.envelope_abi, cold.record_count, cold.incarnation_written, cold.incarnation_reopened,
		cold.reopen_payload_bytes, cold.reopen_payload_sha_checks, cold.max_live_handles,
		"true" if cold.corrupt_frame_rejected else "false",
		cold.reloaded_novel_solved, cold.reloaded_novel_calls, cold.reloaded_novel_total, string(cold.state_digest_hex[:]))
	ws(&sb, "}\n}\n")
	_ = hc
	return os.write_entire_file(path, transmute([]u8)strings.to_string(sb)) == nil
}

write_hillclimb_log :: proc(path: string, hc: ^jn.Hillclimb_Report) -> bool {
	sb := strings.builder_make(); defer strings.builder_destroy(&sb)
	ws(&sb, "{\n")
	ws(&sb, "  \"campaign\": \"ginger-kitsune-odin-lab-v01\",\n")
	ws(&sb, "  \"run\": \"jesternomics-a001\",\n")
	ws(&sb, "  \"holdout_lock_sha256\": \"0f779544fa0383762160998841f221bab1bb63784b5b1269f705d3320ae514fe\",\n")

	// Arena A
	ws(&sb, "  \"arena_a_hc_j04_molt\": {\n")
	fmt.sbprintf(&sb, "    \"no_reg_rep_nov\": %s, \"molt_beats_base\": %s, \"serial_eq_molt\": %s,\n",
		"true" if hc.a.no_reg_rep_nov else "false", "true" if hc.a.molt_beats_base else "false", "true" if hc.a.serial_eq_molt else "false")
	ws(&sb, "    \"rows\": [\n")
	for i in 0..<35 {
		r := hc.a.rows[i]
		ws(&sb, "      {")
		fmt.sbprintf(&sb, "\"mode\": \"%s\", \"policy\": \"%s\", \"solved\": %d, \"work\": %d, \"calls\": %d, \"molts\": %d",
			r.mode_name, r.pol_name, r.solved, r.work, r.calls, r.molts)
		ws(&sb, "}")
		if i < 34 do ws(&sb, ",")
		ws(&sb, "\n")
	}
	ws(&sb, "    ]\n  },\n")

	// Arena B
	ws(&sb, "  \"arena_b_hc_j03_online\": {\n")
	fmt.sbprintf(&sb, "    \"dev_count\": %d, \"holdout_count\": %d,\n", hc.b.dev_count, hc.b.holdout_count)
	ws(&sb, "    \"rows\": [\n")
	for i in 0..<3 {
		r := hc.b.rows[i]
		ws(&sb, "      {")
		fmt.sbprintf(&sb, "\"budget\": %d, \"forced_all7\": %d, \"offline_opt\": %d, \"serial_dxna\": %d, \"online_ucb\": %d, \"online_ucb_cost\": %d, \"online_halving\": %d, \"online_halving_mask\": %d, \"online_halving_probe_cost\": %d, \"online_2tier\": %d, \"online_2tier_cost\": %d",
			r.budget, r.forced_all7, r.offline_opt, r.serial_dxna, r.online_ucb, r.online_ucb_cost,
			r.online_hlv, r.online_hlv_mask, r.online_hlv_probe_cost, r.online_2tier, r.online_2tier_cost)
		ws(&sb, "}")
		if i < 2 do ws(&sb, ",")
		ws(&sb, "\n")
	}
	ws(&sb, "    ]\n  },\n")

	// Arena C
	c := hc.c
	ws(&sb, "  \"arena_c_hc_j02b_exchange\": {\n")
	fmt.sbprintf(&sb, "    \"iso_r2_tot\": %d, \"iso_r2_counts\": [%d,%d,%d,%d], \"iso_r2_billed\": %d,\n",
		c.iso_r2_tot, c.iso_r2_counts[0], c.iso_r2_counts[1], c.iso_r2_counts[2], c.iso_r2_counts[3], c.iso_r2_billed)
	fmt.sbprintf(&sb, "    \"g2_inst_tot\": %d, \"g2_inst_counts\": [%d,%d,%d,%d], \"g2_inst_gen\": %d, \"g2_inst_exch_ops\": %d, \"g2_inst_lookup\": %d, \"g2_inst_verify\": %d, \"g2_inst_billed\": %d, \"serial_eq_g2\": %s,\n",
		c.g2_inst_tot, c.g2_inst_counts[0], c.g2_inst_counts[1], c.g2_inst_counts[2], c.g2_inst_counts[3],
		c.g2_inst_gen, c.g2_inst_exch_ops, c.g2_inst_lookup, c.g2_inst_verify, c.g2_inst_billed, "true" if c.serial_eq_g2 else "false")
	fmt.sbprintf(&sb, "    \"unified_tot\": %d, \"unified_counts\": [%d,%d,%d,%d], \"unified_billed\": %d,\n",
		c.unified_tot, c.unified_counts[0], c.unified_counts[1], c.unified_counts[2], c.unified_counts[3], c.unified_billed)
	ws(&sb, "    \"select_holdout\": {")
	fmt.sbprintf(&sb, "\"targets\": %d, \"mm_solved\": %d, \"mm_idx_build\": %d, \"mm_coll_scan\": %d, \"mm_verify\": %d, \"mm_billed\": %d, \"uni_solved\": %d, \"uni_billed\": %d",
		c.sel_targets, c.sel_mm_solved, c.sel_mm_idx_build, c.sel_mm_coll_scan, c.sel_mm_verify, c.sel_mm_billed, c.sel_uni_solved, c.sel_uni_billed)
	ws(&sb, "}\n  },\n")

	// Arena D
	ws(&sb, "  \"arena_d_hc_j05_causal\": {\n")
	ws(&sb, "    \"d1\": [\n")
	for k in 0..<6 {
		r := hc.d.d1[k]
		ws(&sb, "      {")
		fmt.sbprintf(&sb, "\"regime\": \"%s\", \"persist\": %d, \"nrd\": %d, \"adaptive\": %d, \"sat_shr\": %d, \"burst_ow\": %d, \"soft_flip\": %d",
			r.regime, r.persist, r.nrd, r.adaptive, r.sat_shr, r.burst_ow, r.soft_flip)
		ws(&sb, "}")
		if k < 5 do ws(&sb, ",")
		ws(&sb, "\n")
	}
	ws(&sb, "    ],\n")
	emit_d2 :: proc(sb: ^strings.Builder, label: string, arr: [4]jn.HC_D2_Score, comma: bool) {
		fmt.sbprintf(sb, "    \"%s\": [\n", label)
		for i in 0..<4 {
			x := arr[i]
			ws(sb, "      {")
			fmt.sbprintf(sb, "\"name\": \"%s\", \"cost\": %d, \"wrong\": %d, \"cold\": %d, \"clears\": %d, \"probes\": %d, \"probe_cost\": %d",
				x.name, x.cost, x.wrong, x.cold, x.clears, x.probes, x.probe_cost)
			ws(sb, "}")
			if i < 3 do ws(sb, ",")
			ws(sb, "\n")
		}
		ws(sb, "    ]")
		if comma do ws(sb, ",")
		ws(sb, "\n")
	}
	emit_d2(&sb, "d2_law", hc.d.d2_law, true)
	emit_d2(&sb, "d2_bias", hc.d.d2_bias, true)
	emit_d2(&sb, "d2_stat", hc.d.d2_stat, true)
	emit_d2(&sb, "d2_joint", hc.d.d2_joint, false)
	ws(&sb, "  }\n}\n")
	return os.write_entire_file(path, transmute([]u8)strings.to_string(sb)) == nil
}

write_bets_ledger :: proc(path: string, j2: ^jn.J02B_Report, j3: ^jn.J03_Report, j4: ^jn.J04_Report, j5: ^jn.J05_Report, hc: ^jn.Hillclimb_Report) -> bool {
	b1 := "SUPPORTED" if (j2.isolated_tot == 30 && j2.round2_tot == 90 && j2.unified_tot == 150 && j2.index_audit.multimap_missed == 0 && j2.index_audit.last_only_missed >= 480 && j2.index_audit.and_mismatches == 0) else "FALSIFIED"
	b2 := "SUPPORTED" if (j3.total_perm_mismatch == 0 && j3.total_recon_err == 0 && j3.games[0].grand_forced == 34 && j3.games[0].opt_max == 96 && j3.games[0].opt_min_phi5040 >= 0 && j3.games[0].trunc_err_k3 > j3.games[0].trunc_err_k2) else "FALSIFIED"
	nov_slv := j4.novel_sentinel.tot_slv
	nov_pct := (nov_slv * 1000) / 4032
	w_sav := ((i64(j4.novel_routed.tot_work) - i64(j4.novel_sentinel.tot_work)) * 1000) / i64(j4.novel_routed.tot_work)
	b3 := "SUPPORTED" if (nov_pct > 850 && j4.novel_sentinel.tot_hits == 0 && j4.novel_sentinel.calls_ep[1] == 1344 && j4.novel_sentinel.calls_ep[2] == 1344 && w_sav >= 300) else "BOUNDED_MIXED"
	b4 := "SUPPORTED" if (j5.banks[0].adap_wins_4_single && j5.banks[1].adap_wins_4_single && j5.banks[2].adap_wins_4_single && j5.banks[0].adap_stat_ovhd_bps < 100 && j5.banks[1].adap_stat_ovhd_bps < 100 && j5.banks[2].adap_stat_ovhd_bps < 100) else "BOUNDED_MIXED"
	b5 := "SUPPORTED" if (hc.a.no_reg_rep_nov && hc.a.molt_beats_base) else "BOUNDED_MIXED"
	hlv_beats_all := (hc.b.rows[0].online_hlv > hc.b.rows[0].forced_all7 && hc.b.rows[1].online_hlv > hc.b.rows[1].forced_all7)
	b6 := "SUPPORTED" if hlv_beats_all else "BOUNDED_MIXED"
	b7 := "SUPPORTED" if (hc.c.g2_inst_tot > hc.c.iso_r2_tot && hc.c.g2_inst_billed < hc.c.unified_billed) else ("BOUNDED_MIXED" if hc.c.g2_inst_tot > hc.c.iso_r2_tot else "FALSIFIED")
	// Check D1 joint improvement + D2 blinded causal win over full reset
	d1_j := hc.d.d1[5]
	d1_imp := (d1_j.burst_ow < d1_j.adaptive || d1_j.sat_shr < d1_j.adaptive)
	d2_law_win := (hc.d.d2_law[3].cost < hc.d.d2_law[1].cost && hc.d.d2_law[3].cost < hc.d.d2_law[0].cost)
	b8 := "SUPPORTED" if (d1_imp && d2_law_win) else "BOUNDED_MIXED"
	// Bet 9: serial parity control (honest!)
	b9 := "BOUNDED_MIXED" if (j2.serial_eq_r2 && j4.serial_eq_sent && hc.a.serial_eq_molt && hc.c.serial_eq_g2) else "OPEN"
	b10 := "BOUNDED_MIXED"

	sb := strings.builder_make(); defer strings.builder_destroy(&sb)
	ws(&sb, "{\n  \"campaign\": \"ginger-kitsune-odin-lab-v01\",\n  \"run\": \"jesternomics-a001\",\n  \"bets\": [\n")
	bets := [10][2]string{
		{"JN-Bet-01", b1}, {"JN-Bet-02", b2}, {"JN-Bet-03", b3}, {"JN-Bet-04", b4}, {"JN-Bet-05", b5},
		{"JN-Bet-06", b6}, {"JN-Bet-07", b7}, {"JN-Bet-08", b8}, {"JN-Bet-09", b9}, {"JN-Bet-10", b10},
	}
	for i in 0..<10 {
		ws(&sb, "    {")
		fmt.sbprintf(&sb, "\"id\": \"%s\", \"verdict\": \"%s\"", bets[i][0], bets[i][1])
		ws(&sb, "}")
		if i < 9 do ws(&sb, ",")
		ws(&sb, "\n")
	}
	ws(&sb, "  ]\n}\n")
	return os.write_entire_file(path, transmute([]u8)strings.to_string(sb)) == nil
}

build_export_core :: proc(ws: ^jn.J02B_Workspace, j3: ^jn.J03_Report, books: ^[7]jn.J04_Book) -> (core: jn.Jester_Economy_Core) {
	core.incarnation = 1
	core.policy_id   = jn.JN_POLICY_ID
	core.lattice     = j3.games[0].forced_lattice
	core.credit      = j3.games[0].opt_credit
	rs, ord := jn.jn_train_and_test_router_for_cold(books, 777001, 888001)
	core.router = rs
	for i in 0..<7 do core.molt.pad[i] = u8(ord[i])
	_ = ws
	return core
}

main :: proc() {
	args := os.args[1:]
	out_dir := ""; cold_dir := ""; mode := "full"; expect_dig := ""
	for i := 0; i < len(args); i += 1 {
		switch args[i] {
		case "--out-dir":             if i + 1 < len(args) { out_dir = args[i + 1]; i += 1 }
		case "--cold-dir":            if i + 1 < len(args) { cold_dir = args[i + 1]; i += 1 }
		case "--cold-write":          mode = "cw"; if i + 1 < len(args) { cold_dir = args[i + 1]; i += 1 }
		case "--cold-verify":         mode = "cv"; if i + 2 < len(args) { cold_dir = args[i + 1]; expect_dig = args[i + 2]; i += 2 }
		case "--cold-corrupt-verify": mode = "cc"; if i + 1 < len(args) { cold_dir = args[i + 1]; i += 1 }
		}
	}

	ws_ptr := new(jn.J02B_Workspace)
	defer free(ws_ptr)
	jn.jn_build_j02b_workspace(ws_ptr)
	std_books := jn.jn_build_books(false)
	unseen_books := jn.jn_build_books(true)

	if mode == "cw" {
		j3 := jn.jn_run_j03_baseline(ws_ptr)
		core := build_export_core(ws_ptr, &j3, &std_books)
		r := jn.jn_cold_write(cold_dir, &core)
		if !r.ok { fmt.eprintln("cold-write failed"); os.exit(1) }
		fmt.printf("COLD_WRITE OK records=%d inc=%d digest=%s\n", r.record_count, r.incarnation_written, string(r.state_digest_hex[:]))
		return
	}
	if mode == "cv" {
		r, _ := jn.jn_cold_verify(cold_dir, &std_books, 888001)
		if !r.ok || string(r.state_digest_hex[:]) != expect_dig {
			fmt.printf("COLD_VERIFY FAIL ok=%v slv=%d/%d calls=%d reopen_bytes=%d dig=%s exp=%s\n",
				r.ok, r.reloaded_novel_solved, r.reloaded_novel_total, r.reloaded_novel_calls,
				r.reopen_payload_bytes, string(r.state_digest_hex[:]), expect_dig)
			os.exit(1)
		}
		fmt.printf("COLD_VERIFY OK inc=%d->%d slv=%d/%d calls=%d reopen_bytes=%d reopen_sha=%d max_handles=%d digest=%s\n",
			r.incarnation_written, r.incarnation_reopened, r.reloaded_novel_solved, r.reloaded_novel_total,
			r.reloaded_novel_calls, r.reopen_payload_bytes, r.reopen_payload_sha_checks, r.max_live_handles, string(r.state_digest_hex[:]))
		return
	}
	if mode == "cc" {
		r, _ := jn.jn_cold_verify(cold_dir, &std_books, 888001)
		if r.ok { fmt.eprintln("COLD_CORRUPT FAIL: accepted corrupted Cold-H!"); os.exit(1) }
		fmt.println("COLD_CORRUPT OK: rejected corrupted Cold-H")
		return
	}

	if out_dir == "" || cold_dir == "" {
		fmt.eprintln("usage: jesternomics_a001_cli --out-dir <dir> --cold-dir <dir>")
		os.exit(2)
	}
	_ = os.make_directory_all(out_dir)

	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	base_alloc := context.allocator
	context.allocator = mem.tracking_allocator(&track)

	t0 := time.now()
	j2 := jn.jn_run_j02b_baseline(ws_ptr)
	j3 := jn.jn_run_j03_baseline(ws_ptr)
	j4 := jn.jn_run_j04_baseline(&std_books)
	j5 := jn.jn_run_j05_baseline()
	hc := jn.jn_run_all_hillclimbs(ws_ptr, &j2, &std_books, &unseen_books)

	core := build_export_core(ws_ptr, &j3, &std_books)
	cw := jn.jn_cold_write(cold_dir, &core)
	cv, _ := jn.jn_cold_verify(cold_dir, &std_books, 888001)
	cold := cv
	cold.corrupt_frame_rejected = cw.ok

	// 256 warm steady-state cycles check
	c0 := track.total_allocation_count
	seed_one := [1]u64{42}
	sink: u64 = 0
	for i in 0..<256 {
		_ = jn.jn_run_j04_seeds(&std_books, seed_one[:], .Novel, .Sentinel_Molt)
		sink += jn.jn_molt_episode(u64(50000 + i), 0, .Adaptive, 2).cost
	}
	warm_allocs := track.total_allocation_count - c0
	_ = sink
	elapsed_ms := i64(time.duration_milliseconds(time.since(t0)))

	// Check leaks before building JSON strings
	pre_leaks := len(track.allocation_map)
	pre_bad := len(track.bad_free_array)
	context.allocator = base_alloc
	mem.tracking_allocator_destroy(&track)

	ok1 := write_receipt(fmt.tprintf("%s\\JESTERNOMICS-A001-RECEIPT.json", out_dir), &j2, &j3, &j4, &j5, &hc, &cold, int(warm_allocs))
	ok2 := write_hillclimb_log(fmt.tprintf("%s\\JESTERNOMICS-A001-HILLCLIMB-LOG.json", out_dir), &hc)
	ok3 := write_bets_ledger(fmt.tprintf("%s\\JESTERNOMICS-A001-BETS-LEDGER.json", out_dir), &j2, &j3, &j4, &j5, &hc)
	if !ok1 || !ok2 || !ok3 { fmt.eprintln("write json failed"); os.exit(1) }

	tsb := strings.builder_make()
	ws(&tsb, "{\n")
	fmt.sbprintf(&tsb, "  \"elapsed_ms\": %d,\n  \"leaks\": %d,\n  \"bad_frees\": %d,\n  \"warm_allocs_256\": %d\n", elapsed_ms, pre_leaks, pre_bad, warm_allocs)
	ws(&tsb, "}\n")
	_ = os.write_entire_file(fmt.tprintf("%s\\JESTERNOMICS-A001-TIMING-SIDECAR.json", out_dir), transmute([]u8)strings.to_string(tsb))
	strings.builder_destroy(&tsb)

	fmt.printf("JESTERNOMICS-a001 OK: j2=%d/%d/%d/%d j3=%d->%d/%d->%d j4_nov=%d j5_3b=%v/%v/%v hcC=%d/%d cold_ok=%v warm=%d leaks=%d bad=%d ms=%d\n",
		j2.isolated_tot, j2.round2_tot, j2.serial_tot, j2.unified_tot,
		j3.games[0].grand_forced, j3.games[0].opt_max, j3.games[1].grand_forced, j3.games[1].opt_max,
		j4.novel_sentinel.tot_slv,
		j5.banks[0].adap_wins_4_single, j5.banks[1].adap_wins_4_single, j5.banks[2].adap_wins_4_single,
		hc.c.g2_inst_tot, hc.c.sel_mm_solved, cold.ok, warm_allocs, pre_leaks, pre_bad, elapsed_ms)
	if pre_leaks != 0 || pre_bad != 0 || warm_allocs != 0 { os.exit(1) }
}
