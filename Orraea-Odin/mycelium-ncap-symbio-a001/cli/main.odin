package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import mns "../src"

CFG_NAMES := [18]string{
	"C00_CTRL_OUROBOROS_15W",
	"C01_CTRL_MYC_ONLY_1W",
	"C02_HUB_1CAP_1W",
	"C03_HUB_2CAP_1W",
	"C04_HUB_3CAP_1W",
	"C05_HUB_1CAP_2W",
	"C06_IN_FRONT_1CAP_1W",
	"C07_IN_FRONT_2CAP_1W",
	"C08_ON_TOP_1CAP_1W",
	"C09_ON_TOP_2CAP_1W",
	"C10_NESTED_IN_TILES_1W",
	"C11_PERP_1CAP_1W",
	"C12_PERP_2CAP_1W",
	"C13_PERP_3CAP_2W",
	"C14_HUB_1CAP_1W_SYMBIO",
	"C15_ON_TOP_2CAP_1W_SYMBIO",
	"C16_NESTED_1W_SYMBIO",
	"C17_PERP_2CAP_2W_SYMBIO",
}

main :: proc() {
	t0 := time.now()
	r1 := mns.run_mycelium_ncap_symbio_a001()
	elapsed_ms := time.duration_milliseconds(time.since(t0))
	r2 := mns.run_mycelium_ncap_symbio_a001()
	det_ok := (r1.origin_root == r2.origin_root) && (r1.neg_clamps == r2.neg_clamps)

	fmt.printf("MYCELIUM-NCAP-SYMBIO-A001 | elapsed=%.2f ms | neg_clamps=%d | det_ok=%v | root=0x%016x\n",
		elapsed_ms, r1.neg_clamps, det_ok, r1.origin_root)

	denom7 := f64(7 * mns.MNS_SEEDS * mns.MNS_TICKS)
	denom1 := f64(mns.MNS_SEEDS * mns.MNS_TICKS)

	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	fmt.sbprintf(&b, "{{\n  \"attempt\": \"mycelium-ncap-symbio-a001\",\n  \"elapsed_ms\": %.2f,\n  \"neg_clamps\": %d,\n  \"det_ok\": %v,\n  \"origin_root\": \"0x%016x\",\n  \"rows\": [\n",
		elapsed_ms, r1.neg_clamps, det_ok, r1.origin_root)

	for i := 0; i < 18; i += 1 {
		st := r1.stats[i]
		c7 := 100.0 * f64(st.clean7_hits) / denom7
		n7 := 100.0 * f64(st.noisy7_hits) / denom7
		all14 := 0.5 * (c7 + n7)
		h5 := 100.0 * f64(st.h5_clean_hits) / denom1
		h3 := 100.0 * f64(st.hab_clean_hits[3]) / denom1
		h6 := 100.0 * f64(st.hab_clean_hits[6]) / denom1
		h7n := 100.0 * f64(st.hab_noisy_hits[7]) / denom1
		wh := f64(st.wire_hops_sum) / f64(st.episodes)
		md := f64(st.myc_deliv_sum) / f64(st.episodes)
		ca := f64(st.cap_absorbs) / f64(st.episodes)
		sf := f64(st.symbio_fusions) / f64(st.episodes)

		fmt.printf("%-26s | All14=%6.2f%% (C7=%6.2f%% N20=%6.2f%%) | H3=%5.1f%% H6=%5.1f%% H7n=%5.1f%% H5=%4.1f%% | wire=%4.0f cap=%5.1f sym=%5.1f\n",
			CFG_NAMES[i], all14, c7, n7, h3, h6, h7n, h5, wh, ca, sf)

		comma := "," if i < 17 else ""
		fmt.sbprintf(&b, "    {{\"cfg\":\"%s\",\"all14\":%.4f,\"clean7\":%.4f,\"noisy7\":%.4f,\"h3\":%.4f,\"h6\":%.4f,\"h7n\":%.4f,\"h5\":%.4f,\"wire_ep\":%.1f,\"myc_ep\":%.1f,\"cap_ep\":%.1f,\"sym_ep\":%.1f}}%s\n",
			CFG_NAMES[i], all14, c7, n7, h3, h6, h7n, h5, wh, md, ca, sf, comma)
	}
	fmt.sbprintf(&b, "  ]\n}}\n")

	out_path := "C:/orraea-odin-target/mycelium-ncap-symbio-a001/mns1_results.json"
	if len(os.args) > 1 { out_path = os.args[1] }
	werr := os.write_entire_file(out_path, transmute([]u8)strings.to_string(b))
	if werr != nil {
		fmt.eprintf("ERROR writing %s: %v\n", out_path, werr)
		os.exit(1)
	}
}
