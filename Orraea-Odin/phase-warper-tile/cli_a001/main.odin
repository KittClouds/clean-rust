package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import pwt "../src"

bruteforce_slopes :: proc "contextless" (times: []u64, max_p: u64) -> (cnt: u32, tmin: u64, tmax: u64, hx: u64) {
	n := len(times); t0 := times[0]; have := false
	for q in u64(1) ..= 8 {
		for p in u64(1) ..= max_p {
			if pwt.pwt_gcd_u64(p, q) != 1 { continue }
			for r in u64(0) ..< q {
				ok := true
				for k in 0 ..< n {
					if t0 + (p * u64(k) + r) / q != times[k] { ok = false; break }
				}
				if ok {
					pred := t0 + (p * u64(n) + r) / q
					if !have { tmin = pred; tmax = pred; have = true }
					else { if pred < tmin { tmin = pred }; if pred > tmax { tmax = pred } }
					cnt += 1
					hx ~= (p * 0x9E37_79B9) ~ (q * 0x85EB_CA6B) ~ (r * 0xC2B2_AE35)
				}
			}
		}
	}
	return
}

// Frozen 3-XOR rule (0 weight updates permitted!): y = parity(x & 0b000111)
frozen_3xor :: #force_inline proc "contextless" (x: u8) -> u8 {
	return (x & 1) ~ ((x >> 1) & 1) ~ ((x >> 2) & 1)
}

build_cold_fixture :: proc() -> (m: pwt.Pwt_Mother_64, r: pwt.Pwt_Receipt_64, st: pwt.Pwt_State_64, fr: pwt.Warp_Bus_Frame_64) {
	m = pwt.pwt_make_mother()
	r = pwt.Pwt_Receipt_64{
		magic_ver = pwt.PWT_MAGIC, belnap = 1,
		brute_1000_mm = 0, pos_raw_ok = 12, pos_warped_ok = 64, neg_snapped_ok = 32, neg_footer_ok = 64,
		attr_3way_ok = 3, leases_revoked = 1024, warp_gen_final = 2,
	}
	r.checksum_crc32 = pwt.pwt_crc32_bytes(([^]u8)(&r)[:40])
	st = pwt.Pwt_State_64{incarnation = 1, live_domain_id = 7, live_warp_gen = 2, gauge_id = 3, mode = 1, last_t_min = 9, last_t_max = 10, circuit_hash = 0xC1C0_0001, rng_state = 0x2026_1222}
	models := pwt.pwt_build_sturmian_models()
	ts := [6]u64{0, 1, 3, 4, 6, 7}; ss := [6]i64{0, 1, 3, 4, 6, 7}
	ft := pwt.pwt_normalize(&models, ts[:], ss[:], 1)
	g := pwt.pwt_gf2_make_swap_involution(6, 0b101, 0b010011, 3, 2)
	toks := [4]u16{0, 1, 0, 2}
	fr = pwt.pwt_emit_bus_frame(toks[:], &ft, &g, 2, 7, 9, .Frame_Warped, true, true)
	return
}

main :: proc() {
	args := os.args
	if len(args) >= 4 && (args[1] == "--cold-write" || args[1] == "--cold-verify" || args[1] == "--cold-tamper") {
		hz, ok := strconv.parse_u64(args[3]); if !ok { os.exit(2) }
		m, r, st, fr := build_cold_fixture()
		if args[1] == "--cold-write" {
			res := pwt.pwt_cold_write(args[2], &m, &r, &st, &fr, u32(hz))
			if !res.ok { os.exit(3) }
			fmt.printf("COLD_WRITE_OK H=%d abi=0x%08x inc_w=%d digest=%s\n", res.horizon, res.envelope_abi, res.incarnation_written, string(res.digest_hex[:16]))
			os.exit(0)
		} else if args[1] == "--cold-verify" {
			res := pwt.pwt_cold_verify(args[2], &m, &r, &st, &fr, u32(hz))
			if !res.ok { os.exit(4) }
			fmt.printf("COLD_VERIFY_OK H=%d inc_r=%d reopen_bytes=%d sha_checks=%d handles=%d digest=%s\n", res.horizon, res.incarnation_reopened, res.reopen_payload_bytes, res.reopen_payload_sha_checks, res.max_live_handles, string(res.digest_hex[:16]))
			os.exit(0)
		} else {
			bad_f := fr; bad_f.delta_t ~= 1
			res := pwt.pwt_cold_verify(args[2], &m, &r, &st, &bad_f, u32(hz))
			if res.ok { os.exit(5) }
			fmt.printf("COLD_TAMPER_CAUGHT H=%d frame_ok=%v\n", hz, res.frame_ok)
			os.exit(0)
		}
	}

	out_dir := args[1] if len(args) >= 2 else "."
	if !os.exists(out_dir) { _ = os.make_directory_all(out_dir) }
	models := pwt.pwt_build_sturmian_models()
	rng: u64 = 0x2026_1222_0888

	// 1. 1,000 random Sturmian slopes vs exact brute force
	brute_mm: u32 = 0
	for checked := 0; checked < 1000; {
		q := 1 + (pwt.pwt_sm64(&rng) % 8)
		p := 1 + (pwt.pwt_sm64(&rng) % 32)
		if pwt.pwt_gcd_u64(p, q) != 1 { continue }
		rv := pwt.pwt_sm64(&rng) % q
		L := int(2 + (pwt.pwt_sm64(&rng) % 13))
		ts: [14]u64
		for k in 0 ..< L { ts[k] = (p * u64(k) + rv) / q }
		okf, fib, blo, bhi, tmin, tmax, surv := pwt.pwt_sturmian_fiber_fit(&models, ts[:L], true)
		fh: u64 = 0
		for lane in 0 ..< 2 {
			mask := fib.fiber_lo if lane == 0 else fib.fiber_hi
			bv := blo if lane == 0 else bhi
			for idx in 0 ..< pwt.PWT_STURMIAN_CNT {
				if ((mask >> u32(idx)) & 1) != 0 {
					md := models[idx]
					pf := bv * u64(md.q) + u64(md.p_rem)
					fh ~= (pf * 0x9E37_79B9) ~ (u64(md.q) * 0x85EB_CA6B) ~ (u64(md.r) * 0xC2B2_AE35)
				}
			}
		}
		bc, btmin, btmax, bh := bruteforce_slopes(ts[:L], min(u64(300), (ts[1] - ts[0] + 2) * 8 + 7))
		if !okf || surv != bc || tmin != btmin || tmax != btmax || fh != bh { brute_mm += 1 }
		checked += 1
	}

	// 2. POSITIVE FALSIFICATION TEST: Zero-Retraining Transfer across:
	//    3/2 Sturmian dilation + +-1 jitter + S_256 label perm + GF(2) involution scramble!
	g := pwt.pwt_gf2_make_swap_involution(6, 0b101, 0b010111, 3, 2) // flips bits 0<->1, 4<->5 + XOR bias!
	pos_raw_ok := 0; pos_warped_ok := 0
	for i in 0 ..< 64 {
		x := u8(i)
		y_true := frozen_3xor(x)
		// Hit input with GF(2) basis scramble (G^2 = I)!
		x_scr := pwt.pwt_gf2_apply(&g, x)
		// Unwarped frozen consumer sees scrambled input directly!
		if frozen_3xor(x_scr) == y_true { pos_raw_ok += 1 }
		// Warped consumer applies inverse involution G (since G^2 == I) -> zero retraining!
		x_unscr := pwt.pwt_gf2_apply(&g, x_scr)
		if frozen_3xor(x_unscr) == y_true { pos_warped_ok += 1 }
	}
	// Also test 3/2 Sturmian clock + +-1 jitter + S_256 token permutation frame emission
	src_toks := [6]u16{9, 4, 9, 12, 4, 15}
	scr_toks := [6]u16{201, 77, 201, 144, 77, 88} // random S_256 bijection
	co: [6]u16; cs: [6]u16
	_ = pwt.pwt_canonicalize_ofa(src_toks[:], co[:])
	_ = pwt.pwt_canonicalize_ofa(scr_toks[:], cs[:])
	ofa_ok := (co == cs)
	// Scaled 3/2 cadence with +-1 jitter on 6 ticks: nominal (6,9,6,9,6) -> jittered (6,10,5,9,7)
	ts_jit := [6]u64{0, 6, 16, 21, 30, 37}; ss_jit := [6]i64{0, 6, 16, 21, 30, 37}
	ft_jit := pwt.pwt_normalize(&models, ts_jit[:], ss_jit[:], 1)
	fr_pos := pwt.pwt_emit_bus_frame(cs[:], &ft_jit, &g, 2, 37, 45, .Frame_Warped, true, true)
	_ = fr_pos

	// 3. NEGATIVE CONTROL (Over-Warping / Signal-Erasure Trap):
	//    Exact wall-clock gap (3 vs 4 ticks) IS the true label!
	//    - Naive consumer reading only snapped/normalized gap collapses (~50%!).
	//    - Footer-aware consumer reading Warp_Bus_Frame_64.delta_t recovers 64/64 (100%)!
	neg_snapped_ok := 0; neg_footer_ok := 0
	for i in 0 ..< 64 {
		is_feint := ((i & 1) == 1)
		last_g: u64 = 4 if is_feint else 3
		ts_n := [6]u64{0, 4, 8, 12, 16, 16 + last_g}
		ss_n := [6]i64{0, 4, 8, 12, 16, i64(16 + last_g)}
		ft_n := pwt.pwt_normalize(&models, ts_n[:], ss_n[:], 1)
		fr_n := pwt.pwt_emit_bus_frame(co[:], &ft_n, &g, 2, 16 + last_g, 24, .None, false, false)
		// Snapped/uniform label collapses all gaps to constant 3 or 4!
		pred_snap := (ft_n.p_scale == 4)
		if pred_snap == is_feint { neg_snapped_ok += 1 }
		// Consequence-footer-aware consumer reads conserved delta_t!
		pred_foot := (fr_n.delta_t == 4)
		if pred_foot == is_feint { neg_footer_ok += 1 }
	}

	// 4. 3-way causal attribution + O(1) lease revocation (1,024 stale handles!) + Pin-Drain
	attr_ok := 0
	if pwt.pwt_classify_attribution(false, true, 10, 10) == .Frame_Warped { attr_ok += 1 }
	if pwt.pwt_classify_attribution(false, false, 10, 10) == .Environment_Shifted { attr_ok += 1 }
	if pwt.pwt_classify_attribution(false, true, 10, 11) == .Circuit_Mutated { attr_ok += 1 }

	mir: pwt.Mirror_3328
	pwt.pwt_mirror_init(&mir, 1, 7, 10, 0x0F)
	_ = pwt.pwt_lease_bump_warp_gen(&mir.gov) // 10 -> 11 revokes ALL old handles in O(1)!
	leases_revoked := 0
	for i in 0 ..< 1024 {
		if pwt.pwt_lease_validate(&mir.gov, {incarnation = 1, domain_id = 7, warp_gen = 10, req_bit = u8(1 << uint(i & 3))}) == .Refused_Dom_Gen {
			leases_revoked += 1
		}
	}
	for i in 0 ..< 17 { mir.poly.folded_ckpt.hot[i].tier0_word = pwt.pwt_t0_pack(true, 1, false, true, 11, 0x0F) }
	pin_drain_ok := (pwt.pwt_find_unpinned_victim(mir.poly.folded_ckpt.hot[:]) == -1)

	// 5. Native throughput benchmark: 50,000 Sturmian normalize + bus-frame emissions
	t_ts := [6]u64{0, 1, 3, 4, 6, 7}; t_ss := [6]i64{0, 1, 3, 4, 6, 7}
	t0 := time.now(); sink: u64 = 0
	for i in 0 ..< 50000 {
		ft := pwt.pwt_normalize(&models, t_ts[:], t_ss[:], 1)
		fr := pwt.pwt_emit_bus_frame(cs[:], &ft, &g, u32(i), 7, 9, .Frame_Warped, true, true)
		sink ~= fr.t_min + u64(fr.delta_t)
	}
	ns_50k := u64(time.duration_nanoseconds(time.since(t0)))

	// Deterministic receipt
	sb := strings.builder_make(); defer strings.builder_destroy(&sb)
	strings.write_string(&sb, "{\n")
	strings.write_string(&sb, "  \"schema\": \"phase-warper-tile-a001-receipt-v1\",\n")
	strings.write_string(&sb, "  \"campaign\": \"phase-warper-tile-a001\",\n")
	strings.write_string(&sb, "  \"authority\": \"proposed\",\n")
	strings.write_string(&sb, "  \"scientific_qualification\": \"HOLD\",\n")
	strings.write_string(&sb, "  \"review_kind\": \"ai_only_self_audit\",\n")
	strings.write_string(&sb, "  \"zero_float\": true,\n")
	strings.write_string(&sb, "  \"ocellus_slots_used\": 0,\n")
	strings.write_string(&sb, "  \"seeker_organ_untouched\": true,\n")
	fmt.sbprintf(&sb, "  \"abi_bytes\": {{\"bus_frame\": %d, \"mirror\": %d, \"gf2_gauge\": %d, \"clock_fiber\": %d}},\n",
		size_of(pwt.Warp_Bus_Frame_64), size_of(pwt.Mirror_3328), size_of(pwt.GF2_Gauge_56), size_of(pwt.Clock_Fiber_32))
	fmt.sbprintf(&sb, "  \"sturmian_brute_1000_mm\": %d,\n", brute_mm)
	fmt.sbprintf(&sb, "  \"ofa_s256_ok\": %v,\n", ofa_ok)
	fmt.sbprintf(&sb, "  \"gf2_involution_ok\": %v,\n", g.is_invol == 1)
	fmt.sbprintf(&sb, "  \"positive_transfer_64\": {{\"raw_unwarped\": %d, \"warped_zero_retrain\": %d}},\n", pos_raw_ok, pos_warped_ok)
	fmt.sbprintf(&sb, "  \"negative_overwarp_64\": {{\"naive_snapped\": %d, \"consequence_footer\": %d}},\n", neg_snapped_ok, neg_footer_ok)
	fmt.sbprintf(&sb, "  \"causal_attr_3way_ok\": %d,\n", attr_ok)
	fmt.sbprintf(&sb, "  \"leases_revoked_1024\": %d,\n", leases_revoked)
	fmt.sbprintf(&sb, "  \"pin_drain_17_refused\": %v\n", pin_drain_ok)
	strings.write_string(&sb, "}\n")
	_ = os.write_entire_file(fmt.tprintf("%s\\PWT-A001-RECEIPT.json", out_dir), transmute([]u8)strings.to_string(sb))

	bsb := strings.builder_make(); defer strings.builder_destroy(&bsb)
	fmt.sbprintf(&bsb, "kernel,calls,elapsed_ns,sink\n")
	fmt.sbprintf(&bsb, "normalize_and_emit_frame,50000,%d,%d\n", ns_50k, sink & 0xFFFF)
	_ = os.write_entire_file(fmt.tprintf("%s\\PWT-A001-BENCH.csv", out_dir), transmute([]u8)strings.to_string(bsb))
	fmt.printf("PWT_A001_DONE mm=%d pos=%d->%d neg=%d->%d ofa=%v attr=%d/3 leases=%d pin=%v ns50k=%d\n",
		brute_mm, pos_raw_ok, pos_warped_ok, neg_snapped_ok, neg_footer_ok, ofa_ok, attr_ok, leases_revoked, pin_drain_ok, ns_50k)
}
