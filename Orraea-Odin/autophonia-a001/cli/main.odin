package autophonia_a001_cli

import "core:fmt"
import "core:os"
import "core:strings"
import au "../src"

bstr :: proc(b: bool) -> string {
	return "true" if b else "false"
}

main :: proc() {
	json_path := ""
	for i := 1; i < len(os.args); i += 1 {
		if os.args[i] == "--json" && i + 1 < len(os.args) {
			json_path = os.args[i + 1]
			i += 1
		}
	}

	rep := au.run_autophonia_a001()

	fmt.printf("AUTOPHONIA-A001 · Self-Organizing Distributed Reasoning Field (proposed / HOLD)\n")
	fmt.printf("================================================================================\n")
	fmt.printf("CORE_BYTES: %d B (<= 65,536 B strict charged budget)\n", rep.core_bytes)
	fmt.printf("A1 MODULAR      ok=%v  mono_ops=%d  auto_ops=%d  acc=%dpm(froz=%d,shuf=%d)  K_intra=%d  K_inter=%d  led_err=%d\n",
		rep.a1.ok, rep.a1.monolith_ops, rep.a1.autophonia_ops, rep.a1.autophonia_acc_pm,
		rep.a1.frozen_k_acc_pm, rep.a1.shuffled_gc_acc_pm, rep.a1.intra_mean_k, rep.a1.inter_mean_k, rep.a1.max_ledger_err)
	fmt.printf("A2 LOCAL_SHIFT  ok=%v  mono_recomp=%d  auto_recomp=%d  ratio=%dpm  c2_disturbed=%d  exact=%v\n",
		rep.a2.ok, rep.a2.monolith_recomp_ops, rep.a2.autophonia_recomp_ops, rep.a2.ratio_pm, rep.a2.c2_disturbed_regions, rep.a2.exact_after_shift)
	fmt.printf("A3 CYCLIC_FRUST ok=%v  pair_ok=%v  global_unsat=%v  naive_false_cert=%v  cyc=%v  verdict=%d  auto_false_certs=%d\n",
		rep.a3.ok, rep.a3.pairwise_all_nonempty, rep.a3.true_global_unsat, rep.a3.naive_local_false_cert,
		rep.a3.auto_cycle_detected, rep.a3.auto_verdict, rep.a3.auto_false_certs)
	fmt.printf("A4 OCCLUSION    ok=%v  froz=%dpm  stateless_acyc=%dpm  stateful_acyc=%dpm  hand_cyc=%dpm  AUTO=%dpm  cyc=%v(minK=%d)  led_err=%d\n",
		rep.a4.ok, rep.a4.frozen_k_acc_pm, rep.a4.stateless_acyclic_acc_pm, rep.a4.stateful_acyclic_acc_pm,
		rep.a4.handwired_cycle_acc_pm, rep.a4.autophonia_acc_pm, rep.a4.emergent_cycle_formed, rep.a4.cycle_min_edge_k, rep.a4.max_ledger_err)
	fmt.printf("A5 SKEW_XFER    ok=%v  unaligned_c=%d  aligned_c=%d  dropped=%d  cold_t=%d  warm_t=%d  xfer30=%v\n",
		rep.a5.ok, rep.a5.unaligned_false_contrad, rep.a5.aligned_false_contrad, rep.a5.stale_waves_dropped,
		rep.a5.transfer_cold_ticks, rep.a5.transfer_warm_ticks, rep.a5.ap5_transfer_ge_30pct)
	fmt.printf("A6 DENSE_K8     ok=%v  mono_ops=%d  auto_ops=%d  exact=%v  exceeds_mono=%v  crossover_edges=%d\n",
		rep.a6.ok, rep.a6.monolith_ops, rep.a6.autophonia_ops, rep.a6.auto_exact_ok, rep.a6.auto_exceeds_monolith, rep.a6.crossover_edges)
	fmt.printf("SUMMARY: passed=%d/6  all_ok=%v  origin_root=0x%016x\n", rep.passed_cnt, rep.all_ok, rep.origin_root)

	if json_path != "" {
		b: strings.Builder
		strings.builder_init(&b)
		defer strings.builder_destroy(&b)

		strings.write_string(&b, "{\n")
		fmt.sbprintf(&b, "  \"campaign\": \"autophonia-a001\",\n")
		fmt.sbprintf(&b, "  \"standing\": \"proposed\",\n")
		fmt.sbprintf(&b, "  \"qualification\": \"HOLD\",\n")
		fmt.sbprintf(&b, "  \"core_bytes\": %d,\n", rep.core_bytes)
		fmt.sbprintf(&b, "  \"passed_cnt\": %d,\n", rep.passed_cnt)
		fmt.sbprintf(&b, "  \"all_ok\": %s,\n", bstr(rep.all_ok))
		fmt.sbprintf(&b, "  \"origin_root\": \"0x%016x\",\n", rep.origin_root)

		strings.write_string(&b, "  \"a1\": {")
		fmt.sbprintf(&b, "\"monolith_ops\":%d,\"autophonia_ops\":%d,\"frozen_k_acc_pm\":%d,\"shuffled_gc_acc_pm\":%d,\"autophonia_acc_pm\":%d,\"intra_mean_k\":%d,\"inter_mean_k\":%d,\"max_ledger_err\":%d,\"ap1_ops_le_half\":%s,\"ok\":%s",
			rep.a1.monolith_ops, rep.a1.autophonia_ops, rep.a1.frozen_k_acc_pm, rep.a1.shuffled_gc_acc_pm,
			rep.a1.autophonia_acc_pm, rep.a1.intra_mean_k, rep.a1.inter_mean_k, rep.a1.max_ledger_err, bstr(rep.a1.ap1_ops_le_half), bstr(rep.a1.ok))
		strings.write_string(&b, "},\n")

		strings.write_string(&b, "  \"a2\": {")
		fmt.sbprintf(&b, "\"monolith_recomp_ops\":%d,\"autophonia_recomp_ops\":%d,\"c2_disturbed_regions\":%d,\"ratio_pm\":%d,\"exact_after_shift\":%s,\"ok\":%s",
			rep.a2.monolith_recomp_ops, rep.a2.autophonia_recomp_ops, rep.a2.c2_disturbed_regions, rep.a2.ratio_pm, bstr(rep.a2.exact_after_shift), bstr(rep.a2.ok))
		strings.write_string(&b, "},\n")

		strings.write_string(&b, "  \"a3\": {")
		fmt.sbprintf(&b, "\"pairwise_all_nonempty\":%s,\"true_global_unsat\":%s,\"naive_local_false_cert\":%s,\"auto_cycle_detected\":%s,\"auto_verdict\":%d,\"auto_false_certs\":%d,\"ok\":%s",
			bstr(rep.a3.pairwise_all_nonempty), bstr(rep.a3.true_global_unsat), bstr(rep.a3.naive_local_false_cert),
			bstr(rep.a3.auto_cycle_detected), rep.a3.auto_verdict, rep.a3.auto_false_certs, bstr(rep.a3.ok))
		strings.write_string(&b, "},\n")

		strings.write_string(&b, "  \"a4\": {")
		fmt.sbprintf(&b, "\"frozen_k_acc_pm\":%d,\"stateless_acyclic_acc_pm\":%d,\"stateful_acyclic_acc_pm\":%d,\"handwired_cycle_acc_pm\":%d,\"autophonia_acc_pm\":%d,\"emergent_cycle_formed\":%s,\"cycle_min_edge_k\":%d,\"max_ledger_err\":%d,\"ap4_beats_frozen_acyc\":%s,\"ok\":%s",
			rep.a4.frozen_k_acc_pm, rep.a4.stateless_acyclic_acc_pm, rep.a4.stateful_acyclic_acc_pm, rep.a4.handwired_cycle_acc_pm,
			rep.a4.autophonia_acc_pm, bstr(rep.a4.emergent_cycle_formed), rep.a4.cycle_min_edge_k, rep.a4.max_ledger_err, bstr(rep.a4.ap4_beats_frozen_acyc), bstr(rep.a4.ok))
		strings.write_string(&b, "},\n")

		strings.write_string(&b, "  \"a5\": {")
		fmt.sbprintf(&b, "\"unaligned_false_contrad\":%d,\"aligned_false_contrad\":%d,\"stale_waves_dropped\":%d,\"final_exact_match\":%s,\"transfer_cold_ticks\":%d,\"transfer_warm_ticks\":%d,\"ap5_transfer_ge_30pct\":%s,\"ok\":%s",
			rep.a5.unaligned_false_contrad, rep.a5.aligned_false_contrad, rep.a5.stale_waves_dropped, bstr(rep.a5.final_exact_match),
			rep.a5.transfer_cold_ticks, rep.a5.transfer_warm_ticks, bstr(rep.a5.ap5_transfer_ge_30pct), bstr(rep.a5.ok))
		strings.write_string(&b, "},\n")

		strings.write_string(&b, "  \"a6\": {")
		fmt.sbprintf(&b, "\"monolith_ops\":%d,\"autophonia_ops\":%d,\"auto_exact_ok\":%s,\"auto_exceeds_monolith\":%s,\"crossover_edges\":%d,\"ok\":%s",
			rep.a6.monolith_ops, rep.a6.autophonia_ops, bstr(rep.a6.auto_exact_ok), bstr(rep.a6.auto_exceeds_monolith), rep.a6.crossover_edges, bstr(rep.a6.ok))
		strings.write_string(&b, "}\n")
		strings.write_string(&b, "}\n")

		_ = os.write_entire_file(json_path, transmute([]u8)strings.to_string(b))
	}

	if !rep.all_ok {
		os.exit(1)
	}
}
