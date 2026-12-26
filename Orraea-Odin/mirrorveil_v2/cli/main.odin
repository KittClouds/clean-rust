package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import mv2 "../src"

main :: proc() {
	out_path := ""
	for i := 1; i + 1 < len(os.args); i += 1 {
		if os.args[i] == "--out" {
			out_path = os.args[i + 1]
		}
	}
	if out_path == "" {
		out_path = `C:\orraea-odin-target\mirrorveil_v2\run1\mv2_raw.json`
	}

	t0 := time.now()
	aud := mv2.mv2_run_causal_audit(0)
	epi, r1 := mv2.mv2_run_epistemogenesis(aud.origin_root)
	par, r2 := mv2.mv2_run_parallax(r1)
	anti, anti_samples := mv2.mv2_run_antimorphia(r2)
	trn, r4 := mv2.mv2_run_transmutatio(anti.origin_root)
	spec, spec_profs, traj_k2, spec_k2, final_root := mv2.mv2_run_spectrogenesis(r4)
	elapsed_ms := i64(time.duration_milliseconds(time.since(t0)))

	b := strings.builder_make()
	defer strings.builder_destroy(&b)

	fmt.sbprintln(&b, "{")
	fmt.sbprintf(&b, "  \"schema\": \"MIRRORVEIL-A002-FIVE-REACTIONS-V01\",\n")
	fmt.sbprintf(&b, "  \"seeds\": %d,\n", mv2.MV2_SEEDS)
	fmt.sbprintf(&b, "  \"final_receipt_root\": \"0x%016x\",\n", final_root)

	// Causal audit
	fmt.sbprint(&b, "  \"causal_audit\": {\n")
	fmt.sbprintf(&b, "    \"trials\": %d, \"unseen_tot\": %d, \"zero_raw_ae\": %d, \"zero_walsh_ae\": %d,\n",
		aud.trials, aud.unseen_tot, aud.zero_raw_un_ae, aud.zero_walsh_un_ae)
	fmt.sbprint(&b, "    \"c0100\": {")
	fmt.sbprintf(&b, "\"omega_sum\": %d, \"active_f_sum\": %d, \"raw_ae\": %d, \"walsh_ae\": %d},\n",
		aud.c0100_omega_sum, aud.c0100_active_f_sum, aud.c0100_raw_un_ae, aud.c0100_walsh_un_ae)
	fmt.sbprint(&b, "    \"c0110\": {")
	fmt.sbprintf(&b, "\"omega_sum\": %d, \"active_f_sum\": %d, \"raw_ae\": %d, \"walsh_ae\": %d, \"walsh_beats_raw_seeds\": %d}\n",
		aud.c0110_omega_sum, aud.c0110_active_f_sum, aud.c0110_raw_un_ae, aud.c0110_walsh_un_ae, aud.c0110_bdrop_pos)
	fmt.sbprint(&b, "  },\n")

	// R1: EPISTEMOGENESIS
	fmt.sbprintln(&b, "  \"epistemogenesis\": [")
	for i in 0..<18 {
		r := epi[i]
		comma := "," if i < 17 else ""
		fmt.sbprint(&b, "    {")
		fmt.sbprintf(&b, "\"world\":\"%s\",\"arm\":\"%s\",\"trials\":%d,\"un_ne_ok\":%d,\"un_ne_tot\":%d,\"un_ae\":%d,\"un_tot\":%d,\"grew\":%d,\"exact_basis\":%d,\"asked_data\":%d,\"noise_refuse\":%d,\"fake_births\":%d,\"active_f\":%d,\"packed_b\":%d}%s\n",
			mv2.EPI_WORLD_NAMES[r.world_id], mv2.EPI_ARM_NAMES[r.arm_id], r.trials,
			r.unseen_ne_ok, r.unseen_ne_tot, r.unseen_ae_sum, r.unseen_tot,
			r.grew_cnt, r.exact_basis_hit, r.asked_data_cnt, r.noise_refuse_cnt,
			r.fake_births_sum, r.active_f_sum, r.packed_b_sum, comma)
	}
	fmt.sbprintln(&b, "  ],")

	// R2: PARALLAX
	fmt.sbprintln(&b, "  \"parallax\": [")
	par_arms := [3]string{"PAR_RAW_ONLY", "PAR_MAJORITY_VOTE", "PAR_DISAGREEMENT_CAP"}
	par_worlds := [4]string{"RAW", "WALSH4", "SIGN_ALT", "H2_SPLIT"}
	for i in 0..<12 {
		r := par[i]
		comma := "," if i < 11 else ""
		fmt.sbprint(&b, "    {")
		fmt.sbprintf(&b, "\"world\":\"%s\",\"arm\":\"%s\",\"trials\":%d,\"un_ne_ok\":%d,\"un_ne_tot\":%d,\"un_ae\":%d,\"un_tot\":%d,\"disagree_sum\":%d,\"lossy_rej\":%d,\"chosen\":[%d,%d,%d,%d,%d,%d,%d]}%s\n",
			par_worlds[r.world_id], par_arms[r.arm_id], r.trials,
			r.unseen_ne_ok, r.unseen_ne_tot, r.unseen_ae_sum, r.unseen_tot,
			r.mean_disagree_sum, r.lossy_rejected,
			r.best_obs_counts[0], r.best_obs_counts[1], r.best_obs_counts[2], r.best_obs_counts[3],
			r.best_obs_counts[4], r.best_obs_counts[5], r.best_obs_counts[6], comma)
	}
	fmt.sbprintln(&b, "  ],")

	// R3: ANTIMORPHIA
	fmt.sbprint(&b, "  \"antimorphia\": {\n")
	fmt.sbprintf(&b, "    \"trials\":%d,\"rand_un_ae\":%d,\"trap_un_ae\":%d,\"rand_ne_ok\":%d,\"trap_ne_ok\":%d,\"ne_tot\":%d,\n",
		anti.trials, anti.rand_un_ae_sum, anti.trap_un_ae_sum, anti.rand_ne_ok_sum, anti.trap_ne_ok_sum, anti.ne_tot_sum)
	fmt.sbprintf(&b, "    \"rand_af\":%d,\"trap_af\":%d,\"threshold_pm\":%d,\"test_tp\":%d,\"test_fn\":%d,\"test_tn\":%d,\"test_fp\":%d,\n",
		anti.rand_af_sum, anti.trap_af_sum, anti.threshold_pm, anti.test_tp, anti.test_fn, anti.test_tn, anti.test_fp)
	fmt.sbprintf(&b, "    \"rand_mask_pk_pm_sum\":%d,\"trap_mask_pk_pm_sum\":%d,\"rand_obs_pk_pm_sum\":%d,\"trap_obs_pk_pm_sum\":%d,\n",
		anti.rand_mask_pk_pm, anti.trap_mask_pk_pm, anti.rand_obs_pk_pm, anti.trap_obs_pk_pm)
	fmt.sbprintln(&b, "    \"samples\": [")
	for i in 0..<32 {
		s := anti_samples[i]
		comma := "," if i < 31 else ""
		fmt.sbprint(&b, "      {")
		fmt.sbprintf(&b, "\"seed\":%d,\"is_trap\":%d,\"omg\":%d,\"af\":%d,\"un_ae\":%d,\"mask_pk_pm\":%d,\"obs_pk_pm\":%d}%s\n",
			s.seed_idx, s.is_trap, s.omega_cnt, s.active_f, s.unseen_ae, s.mask_peak_pm, s.obs_peak_pm, comma)
	}
	fmt.sbprintln(&b, "    ]")
	fmt.sbprintln(&b, "  },")

	// R4: TRANSMUTATIO
	fmt.sbprintln(&b, "  \"transmutatio\": [")
	for i in 0..<6 {
		r := trn[i]
		comma := "," if i < 5 else ""
		fmt.sbprint(&b, "    {")
		fmt.sbprintf(&b, "\"arm\":\"%s\",\"unbridgeable\":%d,\"trials\":%d,\"solved\":%d,\"heldout_ok\":%d,\"heldout_tot\":%d,\"false_accepts\":%d,\"evals\":%d}%s\n",
			mv2.TRN_ARM_NAMES[r.arm_id], r.is_unbridgeable, r.trials,
			r.solved, r.heldout_ok, r.heldout_tot, r.false_accepts, r.evals_sum, comma)
	}
	fmt.sbprintln(&b, "  ],")

	// R5: SPECTROGENESIS
	fmt.sbprintln(&b, "  \"spectrogenesis\": {")
	fmt.sbprintln(&b, "    \"arms\": [")
	for i in 0..<3 {
		r := spec[i]
		comma := "," if i < 2 else ""
		fmt.sbprint(&b, "      {")
		fmt.sbprintf(&b, "\"arm\":\"%s\",\"trials\":%d,\"fut_all_ok\":%d,\"fut_all_tot\":%d,\"fut_per_ok\":%d,\"fut_per_tot\":%d,\"fut_noisy_ok\":%d,\"fut_noisy_tot\":%d,\"fut_static_ok\":%d,\"fut_static_tot\":%d,\"org_per\":%d,\"org_noisy\":%d,\"org_static\":%d,\"cls_ok\":%d,\"cls_tot\":%d,\"bytes\":%d}%s\n",
			mv2.SPEC_ARM_NAMES[r.arm_id], r.trials,
			r.fut_all_ok, r.fut_all_tot, r.fut_periodic_ok, r.fut_periodic_tot,
			r.fut_noisy_ok, r.fut_noisy_tot, r.fut_static_ok, r.fut_static_tot,
			r.organs_periodic, r.organs_noisy_waste, r.organs_static_waste,
			r.class_correct, r.class_total, r.resident_bytes, comma)
	}
	fmt.sbprintln(&b, "    ],")
	fmt.sbprintln(&b, "    \"seed0_profiles\": [")
	for k in 0..<mv2.SG_KEYS {
		p := spec_profs[k]
		comma := "," if k < mv2.SG_KEYS - 1 else ""
		fmt.sbprint(&b, "      {")
		fmt.sbprintf(&b, "\"k\":%d,\"true\":\"%s\",\"pred\":\"%s\",\"scalar_err\":%d,\"non_dc\":%d,\"peak\":%d,\"peak_d\":%d,\"peak_pm\":%d,\"grew\":%d}%s\n",
			p.key_id, mv2.SPEC_REGIME_NAMES[p.true_regime], mv2.SPEC_REGIME_NAMES[p.pred_regime],
			p.scalar_err, p.non_dc_l1, p.peak_l1, p.peak_delta, p.peak_pm, p.grew_organ, comma)
	}
	fmt.sbprintln(&b, "    ],")
	fmt.sbprint(&b, "    \"oracle_traj_256\": [")
	for i in 0..<mv2.SG_T {
		if i > 0 { fmt.sbprint(&b, ",") }
		fmt.sbprintf(&b, "%d", traj_k2[i])
	}
	fmt.sbprintln(&b, "],")
	fmt.sbprint(&b, "    \"oracle_fwht_256\": [")
	for i in 0..<mv2.SG_T {
		if i > 0 { fmt.sbprint(&b, ",") }
		fmt.sbprintf(&b, "%d", spec_k2[i])
	}
	fmt.sbprintln(&b, "]")
	fmt.sbprintln(&b, "  }")
	fmt.sbprintln(&b, "}")

	data := strings.to_string(b)
	werr := os.write_entire_file(out_path, transmute([]byte)data)
	if werr != nil {
		fmt.eprintfln("write failed: %v", werr)
		os.exit(1)
	}
	fmt.printfln("MV2_OK elapsed_ms=%d bytes=%d root=0x%016x", elapsed_ms, len(data), final_root)
}
