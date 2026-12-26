package fano_autopoiesis_cli

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import fa "../src"

main :: proc() {
	out_dir := `C:\orraea-odin-target\pantheon\runs\fano-autopoiesis-a001`
	trials := 128
	t0 := time.tick_now()
	counters: fa.Donor_Call_Counters

	// 1. Export exact topology geometry table (proves why Fano PG(2,2) / STS(7) is mathematically unique!)
	sb_t := strings.builder_make()
	defer strings.builder_destroy(&sb_t)
	strings.write_string(&sb_t, "topo_id,n_triples,pair_covered,pair_total,cov_pct_pm,min_load,max_load,lambda_min,lambda_max,diameter\n")
	for ti in 0..<7 {
		sp := fa.build_topo(fa.Topo_Id(ti))
		fmt.sbprintf(&sb_t, "%s,%d,%d,%d,%d,%d,%d,%d,%d,%d\n",
			fa.TOPO_NAMES[ti], sp.n_triples, sp.pair_covered, sp.pair_total,
			fa.fa_permille(u64(sp.pair_covered), u64(sp.pair_total)),
			sp.min_load, sp.max_load, sp.lambda_min, sp.lambda_max, sp.diameter)
	}
	_ = os.write_entire_file(fmt.tprintf("%s/TOPOLOGY-GEOMETRY.csv", out_dir), transmute([]u8)strings.to_string(sb_t))

	// 2. Run ALL 7 Topologies x 8 Organ Configs = 56 combos across all 5 Reality Omega Frontiers!
	//    F3 and F4 run BOTH clean (0% fault) AND hostile (25% wire/memory bit-flip fault)!
	sb_r := strings.builder_make()
	defer strings.builder_destroy(&sb_r)
	strings.write_string(&sb_r, "frontier,topo,cfg,fault_pct,exact,trials,acc_pm,msgs_sent,evals_work,repaired,rejected,macros_born,reuse_hits,swap_ok,swap_rolled\n")
	receipts := make([dynamic]fa.Fa_Receipt_64, 0, 512)
	defer delete(receipts)

	front_names := [6]string{"", "F1_AXIOMATICA", "F2_NOOGENESIS", "F3_COSMOGENESIS", "F4_ANASTASIS", "F5_AUTOTHEORIA"}
	emit :: proc(sb: ^strings.Builder, r: fa.Fa_Receipt_64, list: ^[dynamic]fa.Fa_Receipt_64, fnames: ^[6]string) {
		append(list, r)
		fmt.sbprintf(sb, "%s,%s,%s,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d\n",
			fnames[r.frontier_id], fa.TOPO_NAMES[r.topo_id], fa.CFG_NAMES[r.cfg_id],
			r.fault_pct, r.exact_cnt, r.total_trials, r.acc_pm, r.msgs_sent, r.evals_work,
			r.repaired_cnt, r.rejected_cnt, r.macros_born, r.reuse_hits, r.swap_ok, r.swap_rolled)
	}

	for ti in 0..<7 {
		topo := fa.Topo_Id(ti)
		for ci in 0..<8 {
			cfg := fa.Organ_Cfg(ci)
			base := u64(0xFA40_0000_0000_0000) + u64(ti * 10000 + ci * 1000)
			emit(&sb_r, fa.run_f1_axiomatica(topo, cfg, trials, base + 1, &counters), &receipts, &front_names)
			emit(&sb_r, fa.run_f2_noogenesis(topo, cfg, trials, base + 2, &counters), &receipts, &front_names)
			emit(&sb_r, fa.run_f3_cosmogenesis(topo, cfg, trials, 0, base + 3, &counters), &receipts, &front_names)
			emit(&sb_r, fa.run_f3_cosmogenesis(topo, cfg, trials, 25, base + 4, &counters), &receipts, &front_names)
			emit(&sb_r, fa.run_f4_anastasis(topo, cfg, trials, 0, base + 5, &counters), &receipts, &front_names)
			emit(&sb_r, fa.run_f4_anastasis(topo, cfg, trials, 25, base + 6, &counters), &receipts, &front_names)
			emit(&sb_r, fa.run_f5_autotheoria(topo, cfg, trials, base + 7, &counters), &receipts, &front_names)
		}
	}
	_ = os.write_entire_file(fmt.tprintf("%s/COMBO-MATRIX.csv", out_dir), transmute([]u8)strings.to_string(sb_r))
	if len(receipts) > 0 {
		raw := ([^]u8)(&receipts[0])[:len(receipts) * size_of(fa.Fa_Receipt_64)]
		_ = os.write_entire_file(fmt.tprintf("%s/FANO-RECEIPTS.bin", out_dir), raw)
	}

	// 3. Summary JSON with live donor call counts
	el_ms := i64(time.duration_milliseconds(time.tick_since(t0)))
	sb_s := strings.builder_make()
	defer strings.builder_destroy(&sb_s)
	fmt.sbprintf(&sb_s,
		"{{\n  \"schema\": \"fano-autopoiesis-a001\",\n  \"total_rows\": %d,\n  \"trials_per_cell\": %d,\n  \"elapsed_ms\": %d,\n  \"live_donors\": {{\n    \"gw_bt12_calls\": %d,\n    \"da_axon_calls\": %d,\n    \"axt_crc32_calls\": %d,\n    \"axt_rejected\": %d,\n    \"da_abstained\": %d,\n    \"tb2_syndrome_calls\": %d,\n    \"tb2_repaired\": %d\n  }}\n}}\n",
		len(receipts), trials, el_ms,
		counters.gw_calls, counters.da_calls, counters.axt_calls,
		counters.axt_rejected, counters.da_abstained, counters.tb2_calls, counters.tb2_repaired)
	_ = os.write_entire_file(fmt.tprintf("%s/SUMMARY.json", out_dir), transmute([]u8)strings.to_string(sb_s))

	fmt.printf("FANO_AUTOPOIESIS_OK rows=%d elapsed_ms=%d gw=%d da=%d axt=%d axt_rej=%d tb2=%d tb2_rep=%d\n",
		len(receipts), el_ms, counters.gw_calls, counters.da_calls, counters.axt_calls,
		counters.axt_rejected, counters.tb2_calls, counters.tb2_repaired)
}
