package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import hms "../src"

ARCH_NAMES := [10]string{
	"A0_OUROBOROS_15W",
	"A1_ISOLATED_0W",
	"A2_SPARSE_1W_ONLY",
	"A3_SPARSE_2W_ONLY",
	"A4_0W_FROZEN_GEL",
	"A5_0W_PURE_MYCELIUM",
	"A6_1W_PLUS_MYCELIUM",
	"A7_2W_PLUS_MYCELIUM",
	"A8_RAND_1W_SPAG_MYC",
	"A9_RAND_2W_SPAG_MYC",
}

CFG_NAMES := [2]string{"C0_CRYSTAL", "C1_STORM"}

main :: proc() {
	t0 := time.now()
	rep1 := hms.run_heph_mycelium_spaghetti_a001()
	elapsed_ms := time.duration_milliseconds(time.since(t0))

	// Quick determinism check on origin_root via second pass
	rep2 := hms.run_heph_mycelium_spaghetti_a001()
	det_ok := (rep1.origin_root == rep2.origin_root) && (rep1.neg_clamps == rep2.neg_clamps)

	fmt.printf("HEPH-MYCELIUM-SPAGHETTI-A001 | elapsed=%.2f ms | neg_clamps=%d | det_ok=%v | root=0x%016x\n",
		elapsed_ms, rep1.neg_clamps, det_ok, rep1.origin_root)

	denom7 := f64(7 * hms.HMS1_SEEDS * hms.HMS1_TICKS)
	denom1 := f64(hms.HMS1_SEEDS * hms.HMS1_TICKS)

	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	fmt.sbprintf(&b, "{{\n  \"attempt\": \"heph-mycelium-spaghetti-a001\",\n")
	fmt.sbprintf(&b, "  \"elapsed_ms\": %.2f,\n  \"neg_clamps\": %d,\n  \"det_ok\": %v,\n  \"origin_root\": \"0x%016x\",\n",
		elapsed_ms, rep1.neg_clamps, det_ok, rep1.origin_root)
	fmt.sbprintf(&b, "  \"rows\": [\n")

	for i := 0; i < 20; i += 1 {
		st := rep1.stats[i]
		c7 := 100.0 * f64(st.clean7_hits) / denom7
		n7 := 100.0 * f64(st.noisy7_hits) / denom7
		all14 := 0.5 * (c7 + n7)
		h5 := 100.0 * f64(st.h5_clean_hits) / denom1
		h3 := 100.0 * f64(st.hab_clean_hits[3]) / denom1
		h6 := 100.0 * f64(st.hab_clean_hits[6]) / denom1
		h7n := 100.0 * f64(st.hab_noisy_hits[7]) / denom1
		wh_ep := f64(st.wire_hops_sum) / f64(st.episodes)
		md_ep := f64(st.myc_deliv_sum) / f64(st.episodes)
		mc_ep := f64(st.myc_carve_sum) / f64(st.episodes)
		ops_ep := f64(st.work_ops_sum) / f64(st.episodes)

		fmt.printf("%-10s | %-20s | All14=%6.2f%% (C7=%6.2f%% N20=%6.2f%%) | H3=%5.1f%% H6=%5.1f%% H7n=%5.1f%% H5=%4.1f%% | wire=%6.0f myc=%5.1f carve=%5.0f\n",
			CFG_NAMES[st.cfg_id], ARCH_NAMES[st.arch_id], all14, c7, n7, h3, h6, h7n, h5, wh_ep, md_ep, mc_ep)

		comma := "," if i < 19 else ""
		fmt.sbprintf(&b, "    {{\"cfg\":\"%s\",\"arch\":\"%s\",\"all14\":%.4f,\"clean7\":%.4f,\"noisy7\":%.4f,\"h3\":%.4f,\"h6\":%.4f,\"h7n\":%.4f,\"h5\":%.4f,\"wire_hops_ep\":%.2f,\"myc_deliv_ep\":%.2f,\"myc_carve_ep\":%.2f,\"ops_ep\":%.2f}}%s\n",
			CFG_NAMES[st.cfg_id], ARCH_NAMES[st.arch_id], all14, c7, n7, h3, h6, h7n, h5, wh_ep, md_ep, mc_ep, ops_ep, comma)
	}
	fmt.sbprintf(&b, "  ]\n}}\n")

	out_path := "C:/orraea-odin-target/heph-mycelium-spaghetti-a001/hms1_results.json"
	if len(os.args) > 1 { out_path = os.args[1] }
	werr := os.write_entire_file(out_path, transmute([]u8)strings.to_string(b))
	if werr != nil {
		fmt.eprintf("ERROR writing %s: %v\n", out_path, werr)
		os.exit(1)
	}
}
