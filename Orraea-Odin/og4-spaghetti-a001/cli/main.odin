package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import og4 "../src"

mask_label :: proc(m: u32) -> string {
	switch m {
	case 1:  return "GW"
	case 2:  return "CS"
	case 3:  return "GW+CS"
	case 4:  return "PW"
	case 5:  return "GW+PW"
	case 6:  return "CS+PW"
	case 7:  return "GW+CS+PW"
	case 8:  return "SP"
	case 9:  return "GW+SP"
	case 10: return "CS+SP"
	case 11: return "GW+CS+SP"
	case 12: return "PW+SP"
	case 13: return "GW+PW+SP"
	case 14: return "CS+PW+SP"
	case 15: return "GW+CS+PW+SP"
	}
	return "?"
}

main :: proc() {
	t0 := time.now()
	r1 := og4.run_og4_spaghetti_a001()
	elapsed_ms := time.duration_milliseconds(time.since(t0))
	r2 := og4.run_og4_spaghetti_a001()
	det_ok := (r1.origin_root == r2.origin_root)

	fmt.printf("OG4-SPAGHETTI-A001 (GLASSWING x CHRONOSPINDLE x PHANTOMWING x SPECTRE) | elapsed=%.2f ms | det_ok=%v | root=0x%016x\n",
		elapsed_ms, det_ok, r1.origin_root)
	fmt.printf("%-12s | %7s | %7s | %7s | %7s | %7s | %7s | %s\n",
		"SUBSET", "ALL-5", "W0_PAR", "W1_LAG", "W2_LTF", "W3_PHS", "W4_WILD", "SP_NORM_OK")

	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	fmt.sbprintf(&b, "{{\n  \"attempt\": \"og4-spaghetti-a001\",\n  \"elapsed_ms\": %.2f,\n  \"det_ok\": %v,\n  \"origin_root\": \"0x%016x\",\n  \"rows\": [\n",
		elapsed_ms, det_ok, r1.origin_root)

	for i := 0; i < 15; i += 1 {
		st := r1.stats[i]
		p: [5]f64
		sum: f64 = 0
		for h := 0; h < 5; h += 1 {
			p[h] = 100.0 * f64(st.hab_hits[h]) / f64(st.hab_den[h])
			sum += p[h]
		}
		all5 := sum / 5.0
		fmt.printf("%-12s | %6.2f%% | %6.2f%% | %6.2f%% | %6.2f%% | %6.2f%% | %6.2f%% | %d/%d\n",
			mask_label(st.mask), all5, p[0], p[1], p[2], p[3], p[4], st.sp_norm_ok, st.sp_norm_tot)

		comma := "," if i < 14 else ""
		fmt.sbprintf(&b, "    {{\"subset\":\"%s\",\"mask\":%d,\"all5\":%.4f,\"w0_par\":%.4f,\"w1_lag\":%.4f,\"w2_ltf\":%.4f,\"w3_phs\":%.4f,\"w4_wild\":%.4f,\"sp_norm_ok\":%d,\"sp_norm_tot\":%d}}%s\n",
			mask_label(st.mask), st.mask, all5, p[0], p[1], p[2], p[3], p[4], st.sp_norm_ok, st.sp_norm_tot, comma)
	}
	fmt.sbprintf(&b, "  ]\n}}\n")

	out_path := "C:/orraea-odin-target/og4-spaghetti-a001/og4_results.json"
	if len(os.args) > 1 { out_path = os.args[1] }
	werr := os.write_entire_file(out_path, transmute([]u8)strings.to_string(b))
	if werr != nil {
		fmt.eprintf("ERROR writing %s: %v\n", out_path, werr)
		os.exit(1)
	}
}
