package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import pfa "../../shared"
import w3 ".."

main :: proc() {
	out_dir := "."
	if len(os.args) >= 2 { out_dir = os.args[1] }

	r8 := new(w3.F8_Report); defer free(r8)
	t0 := time.now()
	w3.run_f8_economia(r8)
	ms8 := i64(time.duration_milliseconds(time.diff(t0, time.now())))

	fmt.printf("==================================================================================\n")
	fmt.printf("PANTHEON FRONTIER ASCENSION · WAVE III (F8 ECONOMIA) | elapsed=%d ms | ops=%d\n", ms8, r8.ops)
	fmt.printf("  Gates: shapley=%s warper=%s synapse=%s (selector_beats=%v) | overall=%s\n",
		pfa.disposition_str(r8.shapley_gate), pfa.disposition_str(r8.warper_gate),
		pfa.disposition_str(r8.synapse_gate), r8.selector_beats_best, pfa.disposition_str(r8.overall_gate))
	gnames := [5]string{"REDUNDANT_OR", "COMPLEMENT_AND", "NEG_SYNERGY", "FORKED_FREELOADER", "BUDGET_7"}
	for i in 0 ..< 5 {
		g := r8.attr_games[i]
		fmt.printf("    %-18s | sh0=%8d loo0=%5d obs_p1=%4d causal_p1=%5d mm=%d\n",
			gnames[i], g.shapley_5040_p0, g.loo_p0, g.obs_corr_p1_pm, g.causal_eff_p1_pm, g.perm_mismatch)
	}
	pnames := [6]string{"EXACT_ORACLE", "RANDOM_SUB", "FIXED_FULL", "GREEDY_MARG", "LOO_PRUNE", "SHAPLEY_ADAPT"}
	for i in 0 ..< 6 {
		c := r8.coal_policies[i]
		fmt.printf("    Coalition %-14s | net=%4d gross=%4d probe=%3d bytes=%d\n",
			pnames[i], c.net_utility_med, c.gross_val_med, c.probe_cost_med, c.state_bytes)
	}
	for i in 12 ..< 16 {
		s := r8.synapse_rows[i]
		fmt.printf("    Mixed %-20s | fit=%4d err=%3d p50=%4d p95=%4d sel=%3d eq=%4d\n",
			s.workload_name, s.exact_fit_pm, s.mean_err_q8, s.p50_ops, s.p95_ops, s.selector_ops_p50, s.eq_verified_pm)
	}
	fmt.printf("==================================================================================\n")

	b: strings.Builder
	strings.builder_init(&b); defer strings.builder_destroy(&b)
	strings.write_string(&b, "{\n  \"campaign\": \"pantheon-frontier-ascension-v01\",\n  \"attempt\": \"a001\",\n  \"wave\": \"wave3\",\n  \"standing\": \"proposed\",\n  \"qualification\": \"HOLD\",\n")
	fmt.sbprintf(&b, "  \"total_ops\": %d, \"overall\": \"%s\", \"shapley_gate\": \"%s\", \"warper_gate\": \"%s\", \"synapse_gate\": \"%s\", \"selector_beats_best\": %s, \"holdout_reused_bias\": %d,\n",
		r8.ops, pfa.disposition_str(r8.overall_gate), pfa.disposition_str(r8.shapley_gate),
		pfa.disposition_str(r8.warper_gate), pfa.disposition_str(r8.synapse_gate),
		"true" if r8.selector_beats_best else "false", r8.holdout_reused_bias)

	strings.write_string(&b, "  \"attr_games\": [")
	for i in 0 ..< 5 {
		g := r8.attr_games[i]
		if i > 0 { strings.write_byte(&b, ',') }
		strings.write_byte(&b, '{')
		fmt.sbprintf(&b, "\"game\":\"%s\",\"sh0\":%d,\"sh1\":%d,\"mm\":%d,\"m2\":%d,\"loo0\":%d,\"obs_p1\":%d,\"causal_p1\":%d",
			gnames[i], g.shapley_5040_p0, g.shapley_5040_p1, g.perm_mismatch, g.mobius_order2_max, g.loo_p0, g.obs_corr_p1_pm, g.causal_eff_p1_pm)
		strings.write_byte(&b, '}')
	}
	strings.write_string(&b, "],\n  \"coal_policies\": [")
	for i in 0 ..< 6 {
		c := r8.coal_policies[i]
		if i > 0 { strings.write_byte(&b, ',') }
		strings.write_byte(&b, '{')
		fmt.sbprintf(&b, "\"policy\":\"%s\",\"net\":%d,\"gross\":%d,\"probe\":%d,\"bytes\":%d",
			pnames[i], c.net_utility_med, c.gross_val_med, c.probe_cost_med, c.state_bytes)
		strings.write_byte(&b, '}')
	}
	strings.write_string(&b, "],\n  \"warper_rows\": [")
	for i in 0 ..< 5 {
		w := r8.warper_rows[i]
		if i > 0 { strings.write_byte(&b, ',') }
		strings.write_byte(&b, '{')
		fmt.sbprintf(&b, "\"name\":\"%s\",\"agree_pm\":%d,\"full_ok\":%s,\"admit\":%s",
			w.test_name, w.finite_agree_pm, "true" if w.full_domain_ok else "false", "true" if w.admitted else "false")
		strings.write_byte(&b, '}')
	}
	strings.write_string(&b, "],\n  \"synapse_rows\": [")
	mnames := [4]string{"SINGLE_SWIGLU", "FULL_PURSUIT", "FEISTEL_CONTESTED", "ADAPTIVE_SEL"}
	for i in 0 ..< 16 {
		s := r8.synapse_rows[i]
		if i > 0 { strings.write_byte(&b, ',') }
		strings.write_byte(&b, '{')
		fmt.sbprintf(&b, "\"wk\":\"%s\",\"mode\":\"%s\",\"fit_pm\":%d,\"err_q8\":%d,\"p50\":%d,\"p95\":%d,\"sel\":%d,\"eq_pm\":%d,\"bytes\":%d",
			s.workload_name, mnames[int(s.mode)], s.exact_fit_pm, s.mean_err_q8, s.p50_ops, s.p95_ops, s.selector_ops_p50, s.eq_verified_pm, s.state_bytes)
		strings.write_byte(&b, '}')
	}
	strings.write_string(&b, "]\n}\n")

	out_path := fmt.tprintf("%s/w3_results.json", out_dir)
	err := os.write_entire_file(out_path, transmute([]u8)strings.to_string(b))
	if err != nil {
		fmt.eprintf("ERROR writing %s: %v\n", out_path, err)
		os.exit(1)
	}
	fmt.printf("Wrote %s\n", out_path)
}
