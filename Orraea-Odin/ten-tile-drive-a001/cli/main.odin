package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import ttd "../src"

build_json :: proc(t1: ^ttd.T1_Report, t2: ^ttd.T2_Report, t3: ^ttd.T3_Report, t4: ^ttd.T4_Cbwa_Report, det_ok: bool, origin_root: u64) -> string {
	b: strings.Builder
	strings.builder_init(&b)

	fmt.sbprintf(&b, "{{\"campaign\":\"ten-tile-drive-v01\",\"attempt\":\"a001\",\"standing\":\"proposed\",\"qualification\":\"HOLD\",\"live_donors\":10,\"det_ok\":%v,\"origin_root\":\"0x%016x\",",
		det_ok, origin_root)

	fmt.sbprintf(&b, "\"t1\":{{\"status\":%d,\"gw_bytes\":%d,\"gw_a1_pm\":%d,\"gw_b_pm\":%d,\"gw_resurr_on_pm\":%d,\"gw_resurr_off_pm\":%d,\"gw_alarms\":%d,\"gw_vault_hits\":%d,\"pw_bent_truth\":\"0x%016x\",\"pw_clean_tt\":\"0x%016x\",\"pw_clean_err\":%d,\"pw_clean_bill\":%d,\"pw_poison_tt\":\"0x%016x\",\"pw_poison_err\":%d,\"pw_poison_bill\":%d,\"pw_phase_v4_pm\":%d,\"pw_phase_cum_pm\":%d,\"mim_pw_sure\":%v,\"mim_pw_mistakes\":%d,\"mim_pw_pokes\":%d,\"mim_pw_kind\":%d,\"mim_pw_face\":\"0x%016x\",\"mim_gw_sure\":%d,\"mim_gw_mistakes\":%d,\"mim_gw_pokes\":%d,\"mim_gw_kind\":%d,\"mim_gw_face\":\"0x%016x\",\"mim_gw_bank_n\":%d}},",
		t1.receipt.status, t1.gw_v3_bytes, t1.gw_v3_on_acc_a1_pm, t1.gw_v3_on_acc_b_pm, t1.gw_v3_on_resurr_pm, t1.gw_v3_off_resurr_pm,
		t1.gw_v3_on_alarms, t1.gw_v3_on_vault_hits, t1.pw_bent_truth, t1.pw_bent_clean_tt, t1.pw_bent_clean_err, t1.pw_bent_clean_bill,
		t1.pw_bent_poison_tt, t1.pw_bent_poison_err, t1.pw_bent_poison_bill, t1.pw_phase_v4_pm, t1.pw_phase_cum_pm,
		t1.mim_on_pw_sure, t1.mim_on_pw_mistakes, t1.mim_on_pw_pokes, t1.mim_on_pw_kind, t1.mim_on_pw_face,
		t1.mim_on_gw_sure_wires, t1.mim_on_gw_mistakes, t1.mim_on_gw_pokes, t1.mim_on_gw_kind, t1.mim_on_gw_face, t1.mim_on_gw_bank_n)

	fmt.sbprintf(&b, "\"t2\":{{\"status\":%d,\"bl_plain_per_pm\":%d,\"bl_stem_per_pm\":%d,\"bl_symph_per_pm\":%d,\"bl_symph_lock16\":%d,\"bl_symph_aper_lock\":%d,\"bl_plain_aper_pm\":%d,\"bl_symph_aper_pm\":%d,\"pr2_champ_pm\":%d,\"pr2_incumb_pm\":%d,\"pr2_cheap_pm\":%d,\"pr2_rand_pm\":%d,\"pr2_docks\":%d,\"pr2_morphs\":%d,\"pr2_vetoes\":%d,\"pr2_ops\":%d}},",
		t2.receipt.status, t2.bl_plain_periodic_pm, t2.bl_stem_periodic_pm, t2.bl_symph_periodic_pm, t2.bl_symph_lock_p16_hits,
		t2.bl_symph_aperiodic_lock, t2.bl_plain_aperiodic_pm, t2.bl_symph_aperiodic_pm,
		t2.pr2_champ_pm, t2.pr2_incumb_pm, t2.pr2_cheap_pm, t2.pr2_rand_pm,
		t2.pr2_champ_docks, t2.pr2_champ_morphs, t2.pr2_champ_vetoes, t2.pr2_total_ops)

	fmt.sbprintf(&b, "\"t3\":{{\"status\":%d,\"sc_n8_m0\":%d,\"sc_n8_m6\":%d,\"sc_n16_m0\":%d,\"sc_n16_m6\":%d,\"sc_m6_mem_a\":%d,\"sc_m6_mem_b\":%d,\"sc_m6_mem_c\":%d,\"sc_m6_form\":%d,\"sc_m6_diss\":%d,\"sc_rev_cycle\":%v,\"sc_g3_m3\":%d,\"sc_g3_m6\":%d,\"sc_lerr\":%d,\"sc_nc\":%d,\"sc_ovf\":%d,\"sc_leaks\":%d,\"sc_ops\":%d,\"ygg_1f_pm\":%d,\"ygg_2f_pm\":%d,\"ygg_3f_pm\":%d,\"ygg_tmr_3f_pm\":%d,\"ygg_5f_pm\":%d,\"ygg_beyond\":%d,\"ygg_links\":%d,\"ygg_chain_ok\":%v,\"ygg_root\":\"0x%016x\"}},",
		t3.receipt.status, t3.sc_n8_m0_exact, t3.sc_n8_m6_exact, t3.sc_n16_m0_exact, t3.sc_n16_m6_exact,
		t3.sc_m6_phase_a_mem, t3.sc_m6_phase_b_mem, t3.sc_m6_phase_c_mem, t3.sc_m6_formations, t3.sc_m6_dissolutions,
		t3.sc_m6_rev_cycle, t3.sc_g3_m3_coop, t3.sc_g3_m6_coop, t3.sc_max_lerr, t3.sc_neg_clamps, t3.sc_stress_ovf, t3.sc_wave_leaks, t3.sc_total_ops,
		t3.ygg_aegis_1flip_pm, t3.ygg_aegis_2flip_pm, t3.ygg_aegis_3flip_pm, t3.ygg_tmr_3flip_pm, t3.ygg_aegis_5flip_pm,
		t3.ygg_beyond_flagged, t3.ygg_chain_links, t3.ygg_chain_ok, t3.ygg_chain_root)

	fmt.sbprintf(&b, "\"t4_cbwa\":{{\"status\":%d,\"cbwa_pm5\":%d,\"cbwa_pm6\":%d,\"cbwa_pm6_sat\":%v,\"cbwa_unbound\":%d,\"cbwa_bound\":%d,\"cbwa_nuis\":%d}}}}",
		t4.receipt.status, t4.cbwa_pm5_models, t4.cbwa_pm6_models, t4.cbwa_pm6_xor_sat,
		t4.cbwa_unbound_worlds, t4.cbwa_bound_worlds, t4.cbwa_nuis_projected)

	return strings.to_string(b)
}

main :: proc() {
	t0 := time.now()
	t1_a := ttd.run_t1_three_minds()
	t2_a := ttd.run_t2_rhythm_and_arena()
	t3_a := ttd.run_t3_tissue_and_ygg()
	t4_a := ttd.run_t4_cbwa()
	dt := time.since(t0)

	free_all(context.temp_allocator)
	t1_b := ttd.run_t1_three_minds()
	t2_b := ttd.run_t2_rhythm_and_arena()
	t3_b := ttd.run_t3_tissue_and_ygg()
	t4_b := ttd.run_t4_cbwa()

	det_ok := (t1_a.receipt == t1_b.receipt) && (t2_a.receipt == t2_b.receipt) &&
		(t3_a.receipt == t3_b.receipt) && (t4_a.receipt == t4_b.receipt)
	root := u64(0x7010_2026_0000_0001)
	root = ttd.ttd_fnv_mix(root, t1_a.receipt.origin_root)
	root = ttd.ttd_fnv_mix(root, t2_a.receipt.origin_root)
	root = ttd.ttd_fnv_mix(root, t3_a.receipt.origin_root)
	root = ttd.ttd_fnv_mix(root, t4_a.receipt.origin_root)

	fmt.printf("=== TEN-TILE-DRIVE-A001 (10 Live Frozen Donors, det_ok=%v, elapsed=%.2f ms, root=0x%016x) ===\n",
		det_ok, time.duration_milliseconds(dt), root)

	fmt.printf("\n[T1] Glasswing-V3 x Phantomwing-a003 x Mimesis (status=%d)\n", t1_a.receipt.status)
	fmt.printf("  Glasswing-V3 (%d B): A1=%d pm | B=%d pm | Resurr Vault ON=%d pm vs OFF=%d pm | alarms=%d vault_recalls=%d\n",
		t1_a.gw_v3_bytes, t1_a.gw_v3_on_acc_a1_pm, t1_a.gw_v3_on_acc_b_pm, t1_a.gw_v3_on_resurr_pm, t1_a.gw_v3_off_resurr_pm,
		t1_a.gw_v3_on_alarms, t1_a.gw_v3_on_vault_hits)
	fmt.printf("  Phantomwing-a003: bent_clean err=%d (bill=%d) | bent_1bit_poison err=%d (bill=%d) | phase_stream V4=%d pm vs Cum=%d pm\n",
		t1_a.pw_bent_clean_err, t1_a.pw_bent_clean_bill, t1_a.pw_bent_poison_err, t1_a.pw_bent_poison_bill,
		t1_a.pw_phase_v4_pm, t1_a.pw_phase_cum_pm)
	fmt.printf("  Mimesis -> Phantomwing: sure=%v mistakes=%d pokes=%d kind=%d face=0x%016x\n",
		t1_a.mim_on_pw_sure, t1_a.mim_on_pw_mistakes, t1_a.mim_on_pw_pokes, t1_a.mim_on_pw_kind, t1_a.mim_on_pw_face)
	fmt.printf("  Mimesis -> Glasswing-V3 (bank_n=%d): sure=%d/2 mistakes=%d pokes=%d kind=%d face=0x%016x\n",
		t1_a.mim_on_gw_bank_n, t1_a.mim_on_gw_sure_wires, t1_a.mim_on_gw_mistakes, t1_a.mim_on_gw_pokes, t1_a.mim_on_gw_kind, t1_a.mim_on_gw_face)

	fmt.printf("\n[T2] Symphonia x Blastema-a002 x Proteus-a002 (status=%d)\n", t2_a.receipt.status)
	fmt.printf("  Blastema Periodic: plain=%d pm | stem_self=%d pm | symph_coupled=%d pm (lock16=%d/8)\n",
		t2_a.bl_plain_periodic_pm, t2_a.bl_stem_periodic_pm, t2_a.bl_symph_periodic_pm, t2_a.bl_symph_lock_p16_hits)
	fmt.printf("  Blastema Aperiodic: plain=%d pm | symph_coupled=%d pm (false_locks=%d/8)\n",
		t2_a.bl_plain_aperiodic_pm, t2_a.bl_symph_aperiodic_pm, t2_a.bl_symph_aperiodic_lock)
	fmt.printf("  Proteus-a002 Arena: Champ=%d pm | Incumbent=%d pm | A1_Cheap=%d pm | A5_Rand=%d pm | docks=%d morphs=%d vetoes=%d ops=%d\n",
		t2_a.pr2_champ_pm, t2_a.pr2_incumb_pm, t2_a.pr2_cheap_pm, t2_a.pr2_rand_pm,
		t2_a.pr2_champ_docks, t2_a.pr2_champ_morphs, t2_a.pr2_champ_vetoes, t2_a.pr2_total_ops)

	fmt.printf("\n[T3] Stem-Cell-a004 x Yggdrasil (status=%d)\n", t3_a.receipt.status)
	fmt.printf("  Stem-Cell-a004: N8 M0=%d/8 vs M6=%d/8 | N16 M0=%d/16 vs M6=%d/16 | G3 Coop M3=%d/4 vs M6=%d/4 | G1 rev A->B->C = %d->%d->%d (form=%d diss=%d ok=%v) | lerr=%d nc=%d ovf=%d leaks=%d\n",
		t3_a.sc_n8_m0_exact, t3_a.sc_n8_m6_exact, t3_a.sc_n16_m0_exact, t3_a.sc_n16_m6_exact,
		t3_a.sc_g3_m3_coop, t3_a.sc_g3_m6_coop, t3_a.sc_m6_phase_a_mem, t3_a.sc_m6_phase_b_mem, t3_a.sc_m6_phase_c_mem,
		t3_a.sc_m6_formations, t3_a.sc_m6_dissolutions, t3_a.sc_m6_rev_cycle,
		t3_a.sc_max_lerr, t3_a.sc_neg_clamps, t3_a.sc_stress_ovf, t3_a.sc_wave_leaks)
	fmt.printf("  Yggdrasil AEGIS on live Stem-Cell state: 1f=%d pm 2f=%d pm 3f=%d pm (TMR 3f=%d pm) | 5f=%d pm (beyond_flag=%d/64) | chain=%d links ok=%v\n",
		t3_a.ygg_aegis_1flip_pm, t3_a.ygg_aegis_2flip_pm, t3_a.ygg_aegis_3flip_pm, t3_a.ygg_tmr_3flip_pm,
		t3_a.ygg_aegis_5flip_pm, t3_a.ygg_beyond_flagged, t3_a.ygg_chain_links, t3_a.ygg_chain_ok)

	fmt.printf("\n[T4a] CBWA-V2 Peres-Mermin GF(2) #SAT & Provenance (status=%d)\n", t4_a.receipt.status)
	fmt.printf("  CBWA-V2: PM5_models=%d | PM6_models=%d (xor_sat=%v) | origin_dedup %d->%d | nuisance_proj=%d\n",
		t4_a.cbwa_pm5_models, t4_a.cbwa_pm6_models, t4_a.cbwa_pm6_xor_sat,
		t4_a.cbwa_unbound_worlds, t4_a.cbwa_bound_worlds, t4_a.cbwa_nuis_projected)

	if len(os.args) >= 2 {
		js := build_json(&t1_a, &t2_a, &t3_a, &t4_a, det_ok, root)
		defer delete(js)
		err_w := os.write_entire_file(os.args[1], transmute([]u8)js)
		if err_w != nil {
			fmt.eprintln("ERROR: failed writing report json:", err_w)
			os.exit(1)
		}
	}
}
