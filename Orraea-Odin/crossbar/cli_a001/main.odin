package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import cb "../src"

build_cold_fixture :: proc() -> (m: cb.Cb_Mother_64, r: cb.Cb_Receipt_64, l: [16]u32, ivs: [4]cb.Cb_Interval_16) {
	m = cb.cb_make_mother()
	r = cb.Cb_Receipt_64{
		magic_ver = cb.CB_MAGIC, contract = u8(cb.Cb_Contract.RECRUIT), mode = u8(cb.Cb_Route_Mode.PROTECTED),
		belnap = cb.CB_BELNAP_TRUE, flags = cb.CB_FLAG_ZERO_FLOAT | cb.CB_FLAG_ADMIT_EXACT | cb.CB_FLAG_NULL_SINK | cb.CB_FLAG_SHARED_RCP,
		n_experts = 64, n_requests = 640, hits = 512, ood_fp = 0, id_abstain = 0, shortlist_miss = 0, assignments = 512, max_load = 58,
	}
	r.checksum_crc32 = cb.cb_crc32_bytes(([^]u8)(&r)[:44])
	for i in 0 ..< 16 { l[i] = u32((i + 1) * 7) }
	ivs[0] = cb.Cb_Interval_16{lo = 100, hi = 120}; ivs[1] = cb.Cb_Interval_16{lo = 80, hi = 99}
	ivs[2] = cb.Cb_Interval_16{lo = -10, hi = 5};   ivs[3] = cb.Cb_Interval_16{lo = -50, hi = -20}
	return
}

main :: proc() {
	args := os.args
	if len(args) >= 4 && (args[1] == "--cold-write" || args[1] == "--cold-verify" || args[1] == "--cold-tamper") {
		hz, ok := strconv.parse_u64(args[3]); if !ok { os.exit(2) }
		m, r, l, ivs := build_cold_fixture()
		if args[1] == "--cold-write" {
			res := cb.cb_cold_write(args[2], &m, &r, &l, &ivs, u32(hz))
			if !res.ok { os.exit(3) }
			fmt.printf("COLD_WRITE_OK H=%d abi=0x%08x inc_w=%d digest=%s\n", res.horizon, res.envelope_abi, res.incarnation_written, string(res.digest_hex[:16]))
			os.exit(0)
		} else if args[1] == "--cold-verify" {
			res := cb.cb_cold_verify(args[2], &m, &r, &l, &ivs, u32(hz))
			if !res.ok { os.exit(4) }
			fmt.printf("COLD_VERIFY_OK H=%d inc_r=%d reopen_bytes=%d sha_checks=%d handles=%d digest=%s\n", res.horizon, res.incarnation_reopened, res.reopen_payload_bytes, res.reopen_payload_sha_checks, res.max_live_handles, string(res.digest_hex[:16]))
			os.exit(0)
		} else {
			bad_l := l; bad_l[5] ~= 1
			res := cb.cb_cold_verify(args[2], &m, &r, &bad_l, &ivs, u32(hz))
			if res.ok { os.exit(5) }
			fmt.printf("COLD_TAMPER_CAUGHT H=%d loads_ok=%v\n", hz, res.loads_ok)
			os.exit(0)
		}
	}

	out_dir := args[1] if len(args) >= 2 else "."
	if !os.exists(out_dir) { _ = os.make_directory_all(out_dir) }

	// 1. Exhaustive Q30 Reciprocal (65,536..131,072 = 65,537 denominators!)
	rcp_raw_errs := 0; rcp_errs := 0; rcp_h0 := 0; rcp_h1 := 0; rcp_h2 := 0; rcp_hgt2 := 0
	for s := u64(65536); s <= 131072; s += 1 {
		exact := ((u64(1) << 30) + (s >> 1)) / s
		if cb.cb_inv_q30_zero_div(s) != exact { rcp_raw_errs += 1 }
		r, st := cb.cb_inv_q30_exact(s)
		if r != exact { rcp_errs += 1 }
		switch st {
		case 0: rcp_h0 += 1
		case 1: rcp_h1 += 1
		case 2: rcp_h2 += 1
		case:   rcp_hgt2 += 1
		}
	}

	// 2. Router benchmark across seeds 11, 12, 13 & screening controls
	rsb := strings.builder_make(); defer strings.builder_destroy(&rsb)
	strings.write_string(&rsb, "seed,screen,mode,hits,ood_fp,id_abstain,shortlist_miss,assignments,max_load,dots_eval\n")
	bsb := strings.builder_make(); defer strings.builder_destroy(&bsb)
	strings.write_string(&bsb, "seed,screen,mode,wall_ns\n")
	prot_hits: u32 = 0; prot_ood: u32 = 0; prot_abst: u32 = 0; prot_assign: u32 = 0; raw_assign: u32 = 0
	simhash_miss: u32 = 0; fnv_miss: u32 = 0; sfwht_miss: u32 = 0
	screen_names := [4]string{"sfwht", "simhash", "fnv", "exact_global"}
	mode_names := [3]string{"raw", "admit", "protected"}
	for seed in ([?]u64{11, 12, 13}) {
		for sk in 0 ..< 4 {
			for md in 0 ..< 3 {
				if sk != 0 && md != 2 { continue }
				t0 := time.now()
				st := cb.cb_run_router_stream(seed, cb.Cb_Route_Mode(md), sk)
				dt := u64(time.duration_nanoseconds(time.since(t0)))
				fmt.sbprintf(&rsb, "%d,%s,%s,%d,%d,%d,%d,%d,%d,%d\n", seed, screen_names[sk], mode_names[md], st.hits, st.ood_fp, st.id_abstain, st.shortlist_miss, st.assignments, st.max_load, st.dots_eval)
				fmt.sbprintf(&bsb, "%d,%s,%s,%d\n", seed, screen_names[sk], mode_names[md], dt)
				if sk == 0 && md == 2 { prot_hits += st.hits; prot_ood += st.ood_fp; prot_abst += st.id_abstain; prot_assign += st.assignments; sfwht_miss += st.shortlist_miss }
				if sk == 0 && md == 0 { raw_assign += st.assignments }
				if sk == 1 && md == 2 { simhash_miss += st.shortlist_miss }
				if sk == 2 && md == 2 { fnv_miss += st.shortlist_miss }
			}
		}
	}
	_ = os.write_entire_file(fmt.tprintf("%s\\CB-A001-ROUTER.csv", out_dir), transmute([]u8)strings.to_string(rsb))
	_ = os.write_entire_file(fmt.tprintf("%s\\CB-A001-BENCH.csv", out_dir), transmute([]u8)strings.to_string(bsb))

	// 3. Ecology fixture
	um, bm, ud, bd, fp := cb.cb_run_ecology_fixture()

	// 4. Deterministic receipt
	sb := strings.builder_make(); defer strings.builder_destroy(&sb)
	strings.write_string(&sb, "{\n")
	strings.write_string(&sb, "  \"schema\": \"crossbar-a001-receipt-v1\",\n")
	strings.write_string(&sb, "  \"campaign\": \"crossbar-a001\",\n")
	strings.write_string(&sb, "  \"authority\": \"proposed\",\n")
	strings.write_string(&sb, "  \"scientific_qualification\": \"HOLD\",\n")
	strings.write_string(&sb, "  \"review_kind\": \"ai_only_self_audit\",\n")
	strings.write_string(&sb, "  \"zero_float_native_core\": true,\n")
	strings.write_string(&sb, "  \"ocellus_slots_used\": 0,\n")
	fmt.sbprintf(&sb, "  \"rcp_65537\": {{\"raw_errs\": %d, \"corrected_errs\": %d, \"h0\": %d, \"h1\": %d, \"h2\": %d, \"hgt2\": %d}},\n", rcp_raw_errs, rcp_errs, rcp_h0, rcp_h1, rcp_h2, rcp_hgt2)
	fmt.sbprintf(&sb, "  \"sfwht_protected_3seeds\": {{\"hits\": %d, \"ood_fp\": %d, \"id_abstain\": %d, \"shortlist_miss\": %d, \"assignments\": %d, \"raw_assignments\": %d}},\n", prot_hits, prot_ood, prot_abst, sfwht_miss, prot_assign, raw_assign)
	fmt.sbprintf(&sb, "  \"controls_shortlist_miss\": {{\"sfwht\": %d, \"simhash\": %d, \"fnv\": %d}},\n", sfwht_miss, simhash_miss, fnv_miss)
	fmt.sbprintf(&sb, "  \"ecology\": {{\"unbal_max\": %d, \"bal_max\": %d, \"unbal_dead\": %d, \"bal_dead\": %d, \"family_parity\": %d}}\n", um, bm, ud, bd, fp)
	strings.write_string(&sb, "}\n")
	_ = os.write_entire_file(fmt.tprintf("%s\\CB-A001-RECEIPT.json", out_dir), transmute([]u8)strings.to_string(sb))
	fmt.printf("CB_A001_DONE rcp_errs=%d(raw=%d,h2=%d) prot=%d/1536 ood=%d/384 assign=%d->%d eco=%d->%d dead=%d->%d\n",
		rcp_errs, rcp_raw_errs, rcp_h2, prot_hits, prot_ood, raw_assign, prot_assign, um, bm, ud, bd)
}
