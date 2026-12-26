package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import cy "../src"

ARM_NAMES := [7]string{
	"M0_OUROBOROS_15W",
	"M1_MYC_ONLY_1W",
	"M2_STATIC_ON_TOP_2CAP",
	"M3_PYLARA_HYBRID",
	"M4_ADAPTIVE_CT_1CAP",
	"M5_LUZ_COMPETE_2CAP",
	"M6_LUZ_MITOSIS_CAP",
}

main :: proc() {
	t0 := time.now()
	r1 := cy.run_cytocap_a001()
	elapsed_ms := time.duration_milliseconds(time.since(t0))
	r2 := cy.run_cytocap_a001()
	det_ok := (r1.origin_root == r2.origin_root) && (r1.neg_clamps == r2.neg_clamps)

	fmt.printf("CYTOCAP-A001 | elapsed=%.2f ms | neg_clamps=%d | det_ok=%v | root=0x%016x\n",
		elapsed_ms, r1.neg_clamps, det_ok, r1.origin_root)

	denom7 := f64(7 * cy.CYTO_SEEDS * cy.CYTO_TICKS)
	denom1 := f64(cy.CYTO_SEEDS * cy.CYTO_TICKS)

	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	fmt.sbprintf(&b, "{{\n  \"attempt\": \"cytocap-a001\",\n  \"elapsed_ms\": %.2f,\n  \"neg_clamps\": %d,\n  \"det_ok\": %v,\n  \"origin_root\": \"0x%016x\",\n  \"arms\": [\n",
		elapsed_ms, r1.neg_clamps, det_ok, r1.origin_root)

	for i := 0; i < 7; i += 1 {
		st := r1.arms[i]
		c7 := 100.0 * f64(st.clean7_hits) / denom7
		n7 := 100.0 * f64(st.noisy7_hits) / denom7
		all14 := 0.5 * (c7 + n7)
		h5 := 100.0 * f64(st.h5_clean_hits) / denom1
		h3 := 100.0 * f64(st.hab_clean_hits[3]) / denom1
		h6 := 100.0 * f64(st.hab_clean_hits[6]) / denom1
		h7n := 100.0 * f64(st.hab_noisy_hits[7]) / denom1
		th := 100.0 * f64(st.theseus_post_hits) / f64(st.theseus_post_den)
		wr := f64(st.wire_reads_sum) / f64(st.episodes)
		md := f64(st.myc_deliv_sum) / f64(st.episodes)
		cc := f64(st.cap_comm_sum) / f64(st.episodes)
		tc := f64(st.total_comm_sum) / f64(st.episodes)
		mit := 100.0 * f64(st.mitosis_sum) / f64(st.episodes)
		cdiv := f64(st.comm_div_sum) / f64(st.episodes)

		fmt.printf("%-22s | All14=%6.2f%% (C7=%6.2f%% N20=%6.2f%%) | H3=%5.1f%% H6=%5.1f%% H7n=%5.1f%% H5=%4.1f%% | Theseus=%5.2f%% | Comm=%6.0f (w=%.0f m=%.0f cap=%.0f) | mit=%4.1f%% div=%.2f\n",
			ARM_NAMES[i], all14, c7, n7, h3, h6, h7n, h5, th, tc, wr, md, cc, mit, cdiv)

		comma := "," if i < 6 else ""
		fmt.sbprintf(&b, "    {{\"arm\":\"%s\",\"all14\":%.4f,\"clean7\":%.4f,\"noisy7\":%.4f,\"h3\":%.4f,\"h6\":%.4f,\"h7n\":%.4f,\"h5\":%.4f,\"theseus_post\":%.4f,\"wire_ep\":%.1f,\"myc_ep\":%.1f,\"cap_comm_ep\":%.1f,\"total_comm_ep\":%.1f,\"mitosis_pct\":%.2f,\"comm_div\":%.3f}}%s\n",
			ARM_NAMES[i], all14, c7, n7, h3, h6, h7n, h5, th, wr, md, cc, tc, mit, cdiv, comma)
	}
	fmt.sbprintf(&b, "  ]\n}}\n")

	out_path := "C:/orraea-odin-target/cytocap-a001/cyto_results.json"
	if len(os.args) > 1 { out_path = os.args[1] }
	werr := os.write_entire_file(out_path, transmute([]u8)strings.to_string(b))
	if werr != nil {
		fmt.eprintf("ERROR writing %s: %v\n", out_path, werr)
		os.exit(1)
	}
}
