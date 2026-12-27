package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import tt  "../src"
import gmn "../../gmn-a001/src"

main :: proc() {
	out_path := "C:/orraea-odin-target/twintsugi-beam-a001/tt1_a001_results.json"
	for arg in os.args[1:] {
		if strings.has_prefix(arg, "--out=") { out_path = arg[len("--out="):] }
	}
	t0 := time.now()
	rep := new(tt.Tt_Beam_Report); defer free(rep)
	m   := new(gmn.Gmn_Mesh); defer free(m)
	tt.run_twintsugi_beam_suite(rep, m)
	elapsed_ms := i64(time.duration_milliseconds(time.since(t0)))

	fmt.printf("==========================================================================\n")
	fmt.printf("TWINTSUGI-BEAM-A001 · 1-Byte TwinTsugi + GMN Adaptive Beamforming\n")
	fmt.printf("==========================================================================\n")
	fmt.printf("ops=%d | max_lerr=%d | neg_clamps=%d | cap_drifts=%d | elapsed=%d ms | root=0x%016x\n",
		rep.ops, rep.max_lerr, rep.neg_clamps, rep.t3_cap_drifts, elapsed_ms, rep.root)
	fmt.printf("[T1 · 1-BYTE PROOFS] size(1B)=%dB size(Arr)=%dB | 1B: heals=%d/48 glitch_false=%d welds=%d/8 | Arr[8,4,4]: 1b=%d/128 2b_det=%d/448\n",
		rep.t1_size_1b, rep.t1_size_arr, rep.t1_1b_heals_48, rep.t1_1b_glitch_false, rep.t1_1b_real_welds_8,
		rep.t1_arr_heals_128, rep.t1_arr_det2b_448)
	fmt.printf("[T2 · PHASED ARRAY (E=1536)] single_stealth: pk=%d rx=%d sc=%d | single_brute: pk=%d rx=%d sc=%d | out_phase: pk=%d sc=%d | IN_PHASE: pk=%d rx=%d sc=%d | lerr=%d\n",
		rep.t2_single_stealth_pk, rep.t2_single_stealth_e, rep.t2_single_stealth_sc,
		rep.t2_single_brute_pk, rep.t2_single_brute_e, rep.t2_single_brute_sc,
		rep.t2_array_outphase_pk, rep.t2_array_outphase_sc,
		rep.t2_array_inphase_pk, rep.t2_array_inphase_e, rep.t2_array_inphase_sc, rep.t2_lerr)
	fmt.printf("[T3 · 1-BYTE CLOSED-LOOP STEER] F0_pk=%d (rad_healed=%d glitch_ign=%d false_sw=%d) -> weld=%v F2_pk=%d (off_F0=%d) -> cut=%v failover_pk=%d cap_healed=%d | lerr=%d\n",
		rep.t3_ph0_target_f0_pk, rep.t3_ph0_bitflips_healed, rep.t3_ph0_glitches_ignored, rep.t3_ph0_false_switches,
		rep.t3_ph1_steer_welded, rep.t3_ph1_target_f2_pk, rep.t3_ph1_off_f0_pk,
		rep.t3_ph2_cut_detected, rep.t3_ph2_failover_pk, rep.t3_ph2_healed_edges, rep.t3_lerr)
	fmt.printf("[T4 · 8-BYTE SEC-DED SHEET] 1b_healed=%d 2b_caught=%d nbr_mended=%d glitch_false=%d real_steer=%v final=%d\n",
		rep.t4_1b_healed, rep.t4_2b_caught, rep.t4_nbr_mended, rep.t4_glitch_false_welds, rep.t4_real_steer_ok, rep.t4_final_beam_state)

	sb: strings.Builder
	strings.builder_init(&sb); defer strings.builder_destroy(&sb)
	fmt.sbprintf(&sb, "{{\n"+
		"  \"campaign\": \"physis-mycelium-v01\",\n"+
		"  \"attempt\": \"twintsugi-beam-a001\",\n"+
		"  \"authority\": \"proposed\",\n"+
		"  \"qualification\": \"HOLD\",\n"+
		"  \"elapsed_ms\": %d,\n"+
		"  \"ops\": %d,\n"+
		"  \"max_lerr\": %d,\n"+
		"  \"neg_clamps\": %d,\n"+
		"  \"cap_drifts\": %d,\n"+
		"  \"origin_root\": \"0x%016x\",\n"+
		"  \"t1\": {{\"sz_1b\":%d,\"sz_arr\":%d,\"heals_48\":%d,\"glitch_false\":%d,\"welds_8\":%d,\"arr_1b\":%d,\"arr_2b\":%d}},\n"+
		"  \"t2\": {{\"s_stealth_pk\":%d,\"s_stealth_e\":%d,\"s_stealth_sc\":%d,\"s_brute_pk\":%d,\"s_brute_e\":%d,\"s_brute_sc\":%d,\"out_pk\":%d,\"out_sc\":%d,\"in_pk\":%d,\"in_e\":%d,\"in_sc\":%d,\"lerr\":%d}},\n"+
		"  \"t3\": {{\"f0_pk\":%d,\"rad_healed\":%d,\"glitch_ign\":%d,\"false_sw\":%d,\"weld\":%v,\"f2_pk\":%d,\"off_f0\":%d,\"cut\":%v,\"fail_pk\":%d,\"healed_e\":%d,\"lerr\":%d}},\n"+
		"  \"t4\": {{\"h1b\":%d,\"c2b\":%d,\"nbr_mend\":%d,\"glitch_false\":%d,\"steer_ok\":%v,\"final\":%d}}\n"+
		"}}\n",
		elapsed_ms, rep.ops, rep.max_lerr, rep.neg_clamps, rep.t3_cap_drifts, rep.root,
		rep.t1_size_1b, rep.t1_size_arr, rep.t1_1b_heals_48, rep.t1_1b_glitch_false, rep.t1_1b_real_welds_8, rep.t1_arr_heals_128, rep.t1_arr_det2b_448,
		rep.t2_single_stealth_pk, rep.t2_single_stealth_e, rep.t2_single_stealth_sc,
		rep.t2_single_brute_pk, rep.t2_single_brute_e, rep.t2_single_brute_sc,
		rep.t2_array_outphase_pk, rep.t2_array_outphase_sc,
		rep.t2_array_inphase_pk, rep.t2_array_inphase_e, rep.t2_array_inphase_sc, rep.t2_lerr,
		rep.t3_ph0_target_f0_pk, rep.t3_ph0_bitflips_healed, rep.t3_ph0_glitches_ignored, rep.t3_ph0_false_switches,
		rep.t3_ph1_steer_welded, rep.t3_ph1_target_f2_pk, rep.t3_ph1_off_f0_pk,
		rep.t3_ph2_cut_detected, rep.t3_ph2_failover_pk, rep.t3_ph2_healed_edges, rep.t3_lerr,
		rep.t4_1b_healed, rep.t4_2b_caught, rep.t4_nbr_mended, rep.t4_glitch_false_welds, rep.t4_real_steer_ok, rep.t4_final_beam_state)
	_ = os.write_entire_file(out_path, transmute([]u8)strings.to_string(sb))
}
