package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import ha "../src"

main :: proc() {
	out_path := ""
	for i := 1; i + 1 < len(os.args); i += 1 {
		if os.args[i] == "--out" { out_path = os.args[i + 1] }
	}
	if out_path == "" {
		out_path = `C:\orraea-odin-target\holotsugi-aegis\run1\aegis_raw.json`
	}

	t0 := time.now()
	rep := ha.run_full_aegis_suite()
	elapsed_ms := i64(time.duration_milliseconds(time.since(t0)))

	b := strings.builder_make()
	defer strings.builder_destroy(&b)

	fmt.sbprintln(&b, "{")
	fmt.sbprintln(&b, "  \"schema\": \"HOLOTSUGI-AEGIS-A001-V01\",")
	fmt.sbprintf(&b, "  \"crown_config\": \"1024x512_m10_64KiB_J36\",\n")
	fmt.sbprintf(&b, "  \"final_receipt_root\": \"0x%016x\",\n", rep.final_receipt_root)

	// Suite A: Scaling Ladder
	fmt.sbprintln(&b, "  \"ladder\": [")
	for i in 0..<8 {
		r := rep.ladder[i]
		comma := "," if i < 7 else ""
		fmt.sbprint(&b, "    {")
		fmt.sbprintf(&b, "\"m\":%d,\"w\":%d,\"h\":%d,\"n\":%d,\"bytes\":%d,\"scales\":%d,\"J\":%d,\"wt_e0\":%d,\"fib\":%d,\"wrap_ok\":%v,\"broken\":%d}%s\n",
			r.m, r.w, r.h, r.n_cells, r.sheet_bytes, r.scales, r.degree_j, r.wt_e0, r.fib_pred, r.wrap_ok, r.broken_all, comma)
	}
	fmt.sbprintln(&b, "  ],")

	// Suite B: Erasures
	fmt.sbprintln(&b, "  \"erasures\": [")
	for i in 0..<6 {
		r := rep.erasures[i]
		comma := "," if i < 5 else ""
		fmt.sbprint(&b, "    {")
		fmt.sbprintf(&b, "\"pct\":%d,\"lost\":%d,\"trials\":%d,\"ok\":%d,\"false_fill\":%d,\"beats_sum\":%d}%s\n",
			r.pct, r.lost_cells, r.trials, r.healed_ok, r.false_fill, r.beats_sum, comma)
	}
	fmt.sbprintln(&b, "  ],")

	// Suite C: Bit-Flips
	fmt.sbprintln(&b, "  \"flips\": [")
	for i in 0..<8 {
		r := rep.flips[i]
		comma := "," if i < 7 else ""
		fmt.sbprint(&b, "    {")
		fmt.sbprintf(&b, "\"pct\":%d,\"flips\":%d,\"trials\":%d,\"raw_ok\":%d,\"raw_miscorr\":%d,\"seal_ok\":%d,\"seal_miscorr\":%d,\"seal_refused\":%d,\"iters_sum\":%d}%s\n",
			r.pct, r.flip_cells, r.trials, r.raw_ok, r.raw_miscorr, r.seal_ok, r.seal_miscorr, r.seal_refused, r.iters_sum, comma)
	}
	fmt.sbprintln(&b, "  ],")

	// Suite D: Mixed Damage
	fmt.sbprintln(&b, "  \"mixed\": [")
	for i in 0..<3 {
		r := rep.mixed[i]
		comma := "," if i < 2 else ""
		fmt.sbprint(&b, "    {")
		fmt.sbprintf(&b, "\"erase_pct\":%d,\"flip_pct\":%d,\"trials\":%d,\"ok\":%d,\"miscorr\":%d,\"iters_sum\":%d}%s\n",
			r.erase_pct, r.flip_pct, r.trials, r.healed_ok, r.miscorr, r.iters_sum, comma)
	}
	fmt.sbprintln(&b, "  ],")

	// Adversarial codeword swap
	fmt.sbprint(&b, "  \"adversarial_swap_45568\": {")
	fmt.sbprintf(&b, "\"trials\":%d,\"raw_fooled\":%d,\"seal_caught\":%d,\"k20_caught\":%d},\n",
		rep.adv_swap_trials, rep.adv_swap_raw_fooled, rep.adv_swap_seal_caught, rep.adv_swap_k20_caught)

	// Suite E: PLOTKIN_50_RM10
	fmt.sbprint(&b, "  \"plotkin_rm10\": {")
	fmt.sbprintf(&b, "\"min_d\":%d,\"max_w\":%d,\"exact_half_cnt\":%d,\"ok_45pct\":%d,\"tot_45pct\":%d,\"ok_47pct\":%d,\"tot_47pct\":%d,\"ok_adv131k\":%d,\"tot_adv131k\":%d,\"unique_adv131k\":%d},\n",
		rep.rm_min_d, rep.rm_max_w, rep.rm_exact_half_cnt,
		rep.rm_45pct_ok, rep.rm_45pct_tot, rep.rm_47pct_ok, rep.rm_47pct_tot,
		rep.rm_adv131k_ok, rep.rm_adv131k_tot, rep.rm_adv131k_unique)

	// Suite F: KERDOCK_20
	fmt.sbprint(&b, "  \"kerdock_20\": {")
	fmt.sbprintf(&b, "\"ok_33pct\":%d,\"tot_33pct\":%d,\"ok_40pct\":%d,\"tot_40pct\":%d,\"miscorr_40pct\":%d},\n",
		rep.k20_33pct_ok, rep.k20_33pct_tot, rep.k20_40pct_ok, rep.k20_40pct_tot, rep.k20_40pct_miscorr)

	// Oracle verification vectors
	fmt.sbprintln(&b, "  \"oracle_vectors\": {")
	fmt.sbprint(&b, "    \"payload_96_hex\": \"")
	for x in rep.sample_payload_96 { fmt.sbprintf(&b, "%02x", x) }
	fmt.sbprintln(&b, "\",")
	fmt.sbprint(&b, "    \"tag_32_hex\": \"")
	for x in rep.sample_tag_32 { fmt.sbprintf(&b, "%02x", x) }
	fmt.sbprintln(&b, "\",")
	fmt.sbprintf(&b, "    \"row0_u64_0\": \"0x%016x\",\n", rep.sample_row0_u64_0)
	fmt.sbprintf(&b, "    \"row1_u64_0\": \"0x%016x\",\n", rep.sample_row1_u64_0)
	fmt.sbprintf(&b, "    \"row256_u64_0\": \"0x%016x\",\n", rep.sample_row256_u64_0)
	fmt.sbprintf(&b, "    \"rm_val\": %d,\n", rep.sample_rm_val)
	fmt.sbprintf(&b, "    \"rm_row0_u64_0\": \"0x%016x\",\n", rep.sample_rm_row0_u64_0)
	fmt.sbprintf(&b, "    \"k20_val\": %d,\n", rep.sample_k20_val)
	fmt.sbprintf(&b, "    \"k20_row0_u64_0\": \"0x%016x\"\n", rep.sample_k20_row0_u64_0)
	fmt.sbprintln(&b, "  }")
	fmt.sbprintln(&b, "}")

	data := strings.to_string(b)
	if err := os.write_entire_file(out_path, transmute([]byte)data); err != nil {
		fmt.eprintfln("write failed: %v", err)
		os.exit(1)
	}
	fmt.printfln("AEGIS_OK elapsed_ms=%d bytes=%d root=0x%016x", elapsed_ms, len(data), rep.final_receipt_root)
}
