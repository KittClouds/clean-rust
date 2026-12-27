package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import pr "../src"

main :: proc() {
	t0 := time.now()
	rep := pr.run_pantheon_reactions_a001()
	elapsed_ms := time.duration_milliseconds(time.since(t0))

	// Dual-run determinism verification
	rep2 := pr.run_pantheon_reactions_a001()
	det_ok := (rep.origin_root == rep2.origin_root) && (rep.total_ops == rep2.total_ops)

	fmt.printf("PANTHEON-REACTIONS-A001 · 4 Hall-of-Fame Tile Reactions (Zero-Float, Zero-Do, Zero-Div)\n")
	fmt.printf("elapsed_ms=%.2f total_ops=%d origin_root=0x%016x det_ok=%v all_ok=%v\n\n",
		elapsed_ms, rep.total_ops, rep.origin_root, det_ok, rep.all_ok)

	// ── R1: Physis x Fano ──
	fmt.printf("=== R1 · PHYSIS x FANO: Acquired Working Memory (status=%d) ===\n", rep.r1.receipt.status)
	fmt.printf("cfl_ok=%v silent_rest_ok=%v acquired_beats_mass_and_scram=%v cycle_beats_dag=%v sym_flat=%v\n",
		rep.r1.cfl_ok, rep.r1.silent_rest_ok, rep.r1.acquired_beats_m, rep.r1.cycle_beats_dag, rep.r1.sym_control_flat)
	for a in rep.r1.arms {
		fmt.printf("  %-22s mass=%4d top7=%4d hot=%2d cyc=%-5v rest=%d nc=%d | g4=%4d g8=%4d g12=%4d g16=%4d | sep8=%4d res8=%4d\n",
			a.name, a.total_k_mass, a.top7_k_mass, a.cycle_edges_hot, a.cycle_closed,
			a.wave_sum_postrest, a.neg_clamps, a.recall_gap4_pm, a.recall_gap8_pm,
			a.recall_gap12_pm, a.recall_gap16_pm, a.transit_sep_g8, a.mean_resid_g8)
	}
	fmt.printf("\n")

	// ── R2: Symphonia x Liquitsugi ──
	fmt.printf("=== R2 · SYMPHONIA x LIQUITSUGI: Plasticity Pacemaker (status=%d) ===\n", rep.r2.receipt.status)
	fmt.printf("mean_periodic_I=%d pm periodic_c3_wins=%v shock_recovers=%v aperiodic_honest=%v\n",
		rep.r2.mean_periodic_I, rep.r2.periodic_c3_wins, rep.r2.shock_recovers, rep.r2.aperiodic_honest)
	for s in rep.r2.scenarios {
		fmt.printf("  [%s] P=%d shock=%v I=%+d pm\n", s.label, s.true_period, s.has_phase_shock, s.interaction_pm)
		for a in s.arms {
			fmt.printf("    %-20s acc=%4d pm clean=%4d pm upd=%3d tox_upd=%3d lockP=%2d mean_mu=%2d\n",
				a.name, a.overall_acc_pm, a.clean_acc_pm, a.updates_applied, a.toxic_updates, a.locked_period, a.mean_mu)
		}
	}
	fmt.printf("\n")

	// ── R3: Tubulina x Theseus ──
	fmt.printf("=== R3 · TUBULINA x THESEUS: Developmental Rollback (status=%d) ===\n", rep.r3.receipt.status)
	fmt.printf("b4_beats_all=%v b1_wipes_good=%v b2_fails_majD=%v b3_fails_canc=%v b5_mimic_escapes=%v\n",
		rep.r3.b4_beats_all, rep.r3.b1_wipes_good, rep.r3.b2_fails_majority_d, rep.r3.b3_fails_rule_canc, rep.r3.b5_mimic_escapes)
	for a in rep.r3.arms {
		fmt.printf("  %-22s rule=%4d pm bad_clr=%4d pm good_ret=%4d pm taskA=%4d pm fired=%4d pm\n",
			a.name, a.rule_healed_pm, a.bad_cleared_pm, a.good_retained_pm, a.task_a_score_pm, a.rollback_fired_pm)
	}
	fmt.printf("\n")

	// ── R4: Phantomwing x Chiralia ──
	fmt.printf("=== R4 · PHANTOMWING x CHIRALIA: Structural Perception (status=%d) ===\n", rep.r4.receipt.status)
	fmt.printf("norm_ppm=[%d..%d] unitarity_ok=%v nullspace_exact_0=%v p3_beats_all=%v\n",
		rep.r4.min_norm_ppm, rep.r4.max_norm_ppm, rep.r4.unitarity_ok, rep.r4.nullspace_exact_0, rep.r4.p3_beats_all)
	for d in rep.r4.decoders {
		fmt.printf("  %-26s acc8=%4d pm cw_ccw=%4d pm crater=%4d pm null_honest=%v\n",
			d.name, d.acc_8topo_pm, d.cw_vs_ccw_pm, d.crater_sep_pm, d.null_honest_ok)
	}

	// Emit machine-readable JSON receipt if an output path was passed as argv[1]
	if len(os.args) >= 2 {
		b: strings.Builder
		strings.builder_init(&b)
		defer strings.builder_destroy(&b)
		fmt.sbprintf(&b, "{{\n")
		fmt.sbprintf(&b, "  \"campaign\": \"pantheon-reactions-v01\",\n")
		fmt.sbprintf(&b, "  \"attempt\": \"pantheon-reactions-a001\",\n")
		fmt.sbprintf(&b, "  \"standing\": \"proposed\",\n")
		fmt.sbprintf(&b, "  \"qualification\": \"HOLD\",\n")
		fmt.sbprintf(&b, "  \"review_kind\": \"ai_only_self_audit\",\n")
		fmt.sbprintf(&b, "  \"det_ok\": %v,\n", det_ok)
		fmt.sbprintf(&b, "  \"all_ok\": %v,\n", rep.all_ok)
		fmt.sbprintf(&b, "  \"total_ops\": %d,\n", rep.total_ops)
		fmt.sbprintf(&b, "  \"origin_root\": \"0x%016x\",\n", rep.origin_root)
		fmt.sbprintf(&b, "  \"r1\": {{\n")
		fmt.sbprintf(&b, "    \"status\": %d, \"cfl_ok\": %v, \"silent_rest_ok\": %v, \"acquired_beats_m\": %v, \"cycle_beats_dag\": %v, \"sym_control_flat\": %v,\n",
			rep.r1.receipt.status, rep.r1.cfl_ok, rep.r1.silent_rest_ok, rep.r1.acquired_beats_m, rep.r1.cycle_beats_dag, rep.r1.sym_control_flat)
		fmt.sbprintf(&b, "    \"origin_root\": \"0x%016x\",\n", rep.r1.receipt.origin_root)
		fmt.sbprintf(&b, "    \"arms\": [\n")
		for a, i in rep.r1.arms {
			comma := "," if i + 1 < len(rep.r1.arms) else ""
			fmt.sbprintf(&b, "      {{\"name\":\"%s\",\"mass\":%d,\"top7\":%d,\"hot\":%d,\"cyc\":%v,\"rest\":%d,\"nc\":%d,\"g4\":%d,\"g8\":%d,\"g12\":%d,\"g16\":%d,\"sep8\":%d,\"res8\":%d}}%s\n",
				a.name, a.total_k_mass, a.top7_k_mass, a.cycle_edges_hot, a.cycle_closed, a.wave_sum_postrest, a.neg_clamps,
				a.recall_gap4_pm, a.recall_gap8_pm, a.recall_gap12_pm, a.recall_gap16_pm, a.transit_sep_g8, a.mean_resid_g8, comma)
		}
		fmt.sbprintf(&b, "    ]\n  }},\n")
		fmt.sbprintf(&b, "  \"r2\": {{\n")
		fmt.sbprintf(&b, "    \"status\": %d, \"mean_periodic_I\": %d, \"periodic_c3_wins\": %v, \"shock_recovers\": %v, \"aperiodic_honest\": %v,\n",
			rep.r2.receipt.status, rep.r2.mean_periodic_I, rep.r2.periodic_c3_wins, rep.r2.shock_recovers, rep.r2.aperiodic_honest)
		fmt.sbprintf(&b, "    \"origin_root\": \"0x%016x\",\n", rep.r2.receipt.origin_root)
		fmt.sbprintf(&b, "    \"scenarios\": [\n")
		for s, si in rep.r2.scenarios {
			sc := "," if si + 1 < len(rep.r2.scenarios) else ""
			fmt.sbprintf(&b, "      {{\"label\":\"%s\",\"period\":%d,\"shock\":%v,\"I\":%d,\"c0\":%d,\"c1\":%d,\"c2\":%d,\"c3\":%d,\"c0_tox\":%d,\"c3_tox\":%d,\"c3_lock\":%d}}%s\n",
				s.label, s.true_period, s.has_phase_shock, s.interaction_pm,
				s.arms[0].overall_acc_pm, s.arms[1].overall_acc_pm, s.arms[2].overall_acc_pm, s.arms[3].overall_acc_pm,
				s.arms[0].toxic_updates, s.arms[3].toxic_updates, s.arms[3].locked_period, sc)
		}
		fmt.sbprintf(&b, "    ]\n  }},\n")
		fmt.sbprintf(&b, "  \"r3\": {{\n")
		fmt.sbprintf(&b, "    \"status\": %d, \"b4_beats_all\": %v, \"b1_wipes_good\": %v, \"b2_fails_majD\": %v, \"b3_fails_canc\": %v, \"b5_mimic_escapes\": %v,\n",
			rep.r3.receipt.status, rep.r3.b4_beats_all, rep.r3.b1_wipes_good, rep.r3.b2_fails_majority_d, rep.r3.b3_fails_rule_canc, rep.r3.b5_mimic_escapes)
		fmt.sbprintf(&b, "    \"origin_root\": \"0x%016x\",\n", rep.r3.receipt.origin_root)
		fmt.sbprintf(&b, "    \"arms\": [\n")
		for a, i in rep.r3.arms {
			comma := "," if i + 1 < len(rep.r3.arms) else ""
			fmt.sbprintf(&b, "      {{\"name\":\"%s\",\"rule\":%d,\"bad_clr\":%d,\"good_ret\":%d,\"taskA\":%d,\"fired\":%d}}%s\n",
				a.name, a.rule_healed_pm, a.bad_cleared_pm, a.good_retained_pm, a.task_a_score_pm, a.rollback_fired_pm, comma)
		}
		fmt.sbprintf(&b, "    ]\n  }},\n")
		fmt.sbprintf(&b, "  \"r4\": {{\n")
		fmt.sbprintf(&b, "    \"status\": %d, \"min_norm_ppm\": %d, \"max_norm_ppm\": %d, \"unitarity_ok\": %v, \"nullspace_exact_0\": %v, \"p3_beats_all\": %v,\n",
			rep.r4.receipt.status, rep.r4.min_norm_ppm, rep.r4.max_norm_ppm, rep.r4.unitarity_ok, rep.r4.nullspace_exact_0, rep.r4.p3_beats_all)
		fmt.sbprintf(&b, "    \"origin_root\": \"0x%016x\",\n", rep.r4.receipt.origin_root)
		fmt.sbprintf(&b, "    \"decoders\": [\n")
		for d, i in rep.r4.decoders {
			comma := "," if i + 1 < len(rep.r4.decoders) else ""
			fmt.sbprintf(&b, "      {{\"name\":\"%s\",\"acc8\":%d,\"cw_ccw\":%d,\"crater\":%d,\"null_honest\":%v}}%s\n",
				d.name, d.acc_8topo_pm, d.cw_vs_ccw_pm, d.crater_sep_pm, d.null_honest_ok, comma)
		}
		fmt.sbprintf(&b, "    ]\n  }}\n}}\n")
		_ = os.write_entire_file(os.args[1], transmute([]u8)strings.to_string(b))
	}
}
