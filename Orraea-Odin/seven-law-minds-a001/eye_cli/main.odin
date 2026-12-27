package main

// Standalone live Quantum Mind Eye companion runner (`eye_10_quantum_mind` unmodified!).
// Kept in a separate link unit from top-level `cbwa-v2` because `orraea-eyes/wave2_bedrock/`
// vendors duplicate copies of `package cbwa_v2`, `mnemosyne_bc01`, `dragonfly_spanner`, `kitsune_trace`.

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import eqm "../../eye-tiles/eye_10_quantum_mind/src"

main :: proc() {
	t0 := time.tick_now()
	_, _, _, snap_a, det_a := eqm.eqm_run_tile()
	dt_ms := time.duration_milliseconds(time.tick_since(t0))
	free_all(context.temp_allocator)

	_, _, _, snap_b, det_b := eqm.eqm_run_tile()
	det_ok := (snap_a == snap_b) && (det_a.all_ok == det_b.all_ok) && (det_a.pm_cf_dual_x1e6 == det_b.pm_cf_dual_x1e6)

	fmt.printf("=== SEVEN-LAW-MINDS-A001 · LIVE QUANTUM MIND EYE (det_ok=%v, elapsed=%.2f ms) ===\n", det_ok, dt_ms)
	fmt.printf("  all_ok=%v 4verdicts=%v pm_lift=%v specker_nolift=%v pm_cf_dual_x1e6=%d\n",
		det_a.all_ok, det_a.four_verdicts_ok, det_a.pm_lift_ok, det_a.specker_nolift_ok, det_a.pm_cf_dual_x1e6)
	fmt.printf("  cliff2q=%d cliff3q=%d tab_pm=%d/%d tab_ghz=%d/%d betti1=%d lossy_ref=%v inf_ref=%v imposs_belnap=%d\n",
		det_a.clifford_2q_ok, det_a.clifford_3q_ok, det_a.tab_pm_ok, det_a.tab_pm_trials,
		det_a.tab_ghz_ok, det_a.tab_ghz_trials, det_a.betti1_12ctx, det_a.lossy_refused, det_a.inf_refused, det_a.imposs.belnap)

	if len(os.args) >= 2 {
		b: strings.Builder
		strings.builder_init(&b)
		defer strings.builder_destroy(&b)
		strings.write_string(&b, "{")
		fmt.sbprintf(&b, "\"donor\":\"eye_10_quantum_mind\",\"det_ok\":%v,\"all_ok\":%v,\"four_verdicts_ok\":%v,\"pm_lift_ok\":%v,\"specker_nolift_ok\":%v,\"pm_cf_dual_x1e6\":%d,\"clifford_2q_ok\":%d,\"clifford_3q_ok\":%d,\"tab_pm_ok\":%d,\"tab_pm_trials\":%d,\"tab_ghz_ok\":%d,\"tab_ghz_trials\":%d,\"betti1_12ctx\":%d,\"lossy_refused\":%v,\"inf_refused\":%v,\"imposs_belnap\":%d,\"imposs_witness\":\"0x%016x\",\"snap0\":\"0x%016x\"",
			det_ok, det_a.all_ok, det_a.four_verdicts_ok, det_a.pm_lift_ok, det_a.specker_nolift_ok, det_a.pm_cf_dual_x1e6,
			det_a.clifford_2q_ok, det_a.clifford_3q_ok, det_a.tab_pm_ok, det_a.tab_pm_trials,
			det_a.tab_ghz_ok, det_a.tab_ghz_trials, det_a.betti1_12ctx, det_a.lossy_refused, det_a.inf_refused,
			det_a.imposs.belnap, det_a.imposs.witness, snap_a[0])
		strings.write_string(&b, "}\n")
		err_w := os.write_entire_file(os.args[1], transmute([]u8)strings.to_string(b))
		if err_w != nil {
			fmt.eprintln("ERROR writing eye JSON:", err_w)
			os.exit(1)
		}
	}
	if !det_ok || !det_a.all_ok { os.exit(1) }
}
