package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import ms "../src"

main :: proc() {
	t0 := time.now()
	rep1 := ms.run_mycelium_scale_a001()
	elapsed_ms := time.duration_milliseconds(time.since(t0))
	rep2 := ms.run_mycelium_scale_a001()

	det_ok := (rep1.receipt.origin_root == rep2.receipt.origin_root) &&
		(rep1.w1 == rep2.w1) && (rep1.w2 == rep2.w2) && (rep1.w3 == rep2.w3)

	fmt.printf("MYCELIUM-SCALE-A001 | elapsed=%.2f ms | neg_clamps=%d | ops=%d | det_ok=%v | root=0x%016x\n",
		elapsed_ms, rep1.neg_clamps, rep1.ops, det_ok, rep1.receipt.origin_root)

	fmt.printf("W1 DISTANCE: 1D base=%d -> low_damp=%d -> relay_live=%d (%dp, %d fires; cold_ctrl=%d/%d fires; rest_u0=%v warm=%v/%dp) | 2D_32x32 base=%d -> breaker=%d (%dp)\n",
		rep1.w1.base_1d_reach, rep1.w1.low_damp_1d_reach,
		rep1.w1.relay_live_1d_reach, rep1.w1.relay_live_pulses, rep1.w1.relay_live_fires,
		rep1.w1.relay_cold_1d_reach, rep1.w1.relay_cold_fires,
		rep1.w1.relay_silent_rest_ok, rep1.w1.relay_warm_probe_ok, rep1.w1.relay_warm_pulses,
		rep1.w1.base_2d_32_reach, rep1.w1.breaker_2d_32_reach, rep1.w1.breaker_2d_32_pulses)

	fmt.printf("W2 STEALTH:  BASE(theta=16,A=256) orient=%d/96 band=%d/96 joint=%d/96 mean_scars=%d | STEALTH(theta=256,u=252) orient=%d/96 band=%d/96 joint=%d/96 max_scars=%d cold_leak=%d rx_min=%d\n",
		rep1.w2.base_orient_ok, rep1.w2.base_band_ok, rep1.w2.base_joint_ok, rep1.w2.base_mean_d_meas,
		rep1.w2.stealth_orient_ok, rep1.w2.stealth_band_ok, rep1.w2.stealth_joint_ok,
		rep1.w2.stealth_max_d_meas, rep1.w2.stealth_cold_leakage, rep1.w2.stealth_carved_rx_min)

	fmt.printf("W3 GRANULAR: MONO_16x16(A=68) max_sig=%d par4=%d/16 | HIER_4BIT(A=68) %d/16 (S16=%d/16) | HIER_8BIT(A=68) %d/256 (S16=%d/256)\n",
		rep1.w3.mono_16_max_sig, rep1.w3.mono_16_parity4_ok,
		rep1.w3.hier_4bit_ok, rep1.w3.hier_4bit_s16_ok,
		rep1.w3.hier_8bit_ok, rep1.w3.hier_8bit_s16_ok)

	// Emit JSON to C:/orraea-odin-target/mycelium-scale-a001/mycelium_scale_a001_results.json
	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	fmt.sbprintf(&b, "{{\n")
	fmt.sbprintf(&b, "  \"attempt\": \"mycelium-scale-a001\",\n")
	fmt.sbprintf(&b, "  \"elapsed_ms\": %.2f,\n", elapsed_ms)
	fmt.sbprintf(&b, "  \"neg_clamps\": %d,\n", rep1.neg_clamps)
	fmt.sbprintf(&b, "  \"ops\": %d,\n", rep1.ops)
	fmt.sbprintf(&b, "  \"det_ok\": %v,\n", det_ok)
	fmt.sbprintf(&b, "  \"origin_root\": \"0x%016x\",\n", rep1.receipt.origin_root)
	fmt.sbprintf(&b, "  \"w1\": {{\n")
	fmt.sbprintf(&b, "    \"base_1d_reach\": %d, \"low_damp_1d_reach\": %d,\n", rep1.w1.base_1d_reach, rep1.w1.low_damp_1d_reach)
	fmt.sbprintf(&b, "    \"relay_cold_1d_reach\": %d, \"relay_cold_fires\": %d,\n", rep1.w1.relay_cold_1d_reach, rep1.w1.relay_cold_fires)
	fmt.sbprintf(&b, "    \"relay_live_1d_reach\": %d, \"relay_live_pulses\": %d, \"relay_live_fires\": %d,\n", rep1.w1.relay_live_1d_reach, rep1.w1.relay_live_pulses, rep1.w1.relay_live_fires)
	fmt.sbprintf(&b, "    \"relay_silent_rest_ok\": %v, \"relay_warm_probe_ok\": %v, \"relay_warm_pulses\": %d,\n", rep1.w1.relay_silent_rest_ok, rep1.w1.relay_warm_probe_ok, rep1.w1.relay_warm_pulses)
	fmt.sbprintf(&b, "    \"base_2d_32_reach\": %d, \"breaker_2d_32_reach\": %d, \"breaker_2d_32_pulses\": %d\n", rep1.w1.base_2d_32_reach, rep1.w1.breaker_2d_32_reach, rep1.w1.breaker_2d_32_pulses)
	fmt.sbprintf(&b, "  }},\n")
	fmt.sbprintf(&b, "  \"w2\": {{\n")
	fmt.sbprintf(&b, "    \"base_orient_ok\": %d, \"base_band_ok\": %d, \"base_joint_ok\": %d, \"base_mean_d_meas\": %d,\n", rep1.w2.base_orient_ok, rep1.w2.base_band_ok, rep1.w2.base_joint_ok, rep1.w2.base_mean_d_meas)
	fmt.sbprintf(&b, "    \"stealth_orient_ok\": %d, \"stealth_band_ok\": %d, \"stealth_joint_ok\": %d,\n", rep1.w2.stealth_orient_ok, rep1.w2.stealth_band_ok, rep1.w2.stealth_joint_ok)
	fmt.sbprintf(&b, "    \"stealth_max_d_meas\": %d, \"stealth_cold_leakage\": %d, \"stealth_carved_rx_min\": %d\n", rep1.w2.stealth_max_d_meas, rep1.w2.stealth_cold_leakage, rep1.w2.stealth_carved_rx_min)
	fmt.sbprintf(&b, "  }},\n")
	fmt.sbprintf(&b, "  \"w3\": {{\n")
	fmt.sbprintf(&b, "    \"mono_16_max_sig\": %d, \"mono_16_parity4_ok\": %d,\n", rep1.w3.mono_16_max_sig, rep1.w3.mono_16_parity4_ok)
	fmt.sbprintf(&b, "    \"hier_4bit_ok\": %d, \"hier_4bit_s16_ok\": %d, \"hier_4bit_const_amp\": %d,\n", rep1.w3.hier_4bit_ok, rep1.w3.hier_4bit_s16_ok, rep1.w3.hier_4bit_const_amp)
	fmt.sbprintf(&b, "    \"hier_8bit_ok\": %d, \"hier_8bit_s16_ok\": %d, \"hier_8bit_const_amp\": %d\n", rep1.w3.hier_8bit_ok, rep1.w3.hier_8bit_s16_ok, rep1.w3.hier_8bit_const_amp)
	fmt.sbprintf(&b, "  }}\n")
	fmt.sbprintf(&b, "}}\n")

	out_path := "C:/orraea-odin-target/mycelium-scale-a001/mycelium_scale_a001_results.json"
	if len(os.args) > 1 { out_path = os.args[1] }
	werr := os.write_entire_file(out_path, transmute([]u8)strings.to_string(b))
	if werr != nil {
		fmt.eprintf("ERROR writing %s: %v\n", out_path, werr)
		os.exit(1)
	}
}
