package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import chr "../src"

sym_nearest_scalar :: #force_inline proc "contextless" (v: i32, p: int) -> i32 {
	if p <= 0 { return v }
	h := i32(1) << uint(p - 1)
	if v >= 0 { return (v + h) >> uint(p) }
	return -(((-v) + h) >> uint(p))
}

build_cold_fixture :: proc() -> (m: chr.Chr_Mother_64, r: chr.Chr_Receipt_64, clk: [2]chr.Chr_Clock_32, snap: [8]u64) {
	m = chr.chr_make_mother()
	r = chr.Chr_Receipt_64{
		magic_ver = chr.CHR_MAGIC, profile = u8(chr.Chr_Profile.CONSERVED_TRAP), adder_kind = u8(chr.Chr_Adder_Kind.RCA),
		belnap = chr.CHR_BELNAP_TRUE, flags = chr.CHR_FLAG_ZERO_FLOAT | chr.CHR_FLAG_MUL_FREE | chr.CHR_FLAG_CONSERVED | chr.CHR_FLAG_REVERSIBLE | chr.CHR_FLAG_CLOCK_LOCK,
		lanes = 64, state_width = 10, res_width = 10, payload_bytes = size_of(chr.Chr_Conserved_Trap_408), committed_t = 256,
	}
	r.checksum_crc32 = chr.chr_crc32_bytes(([^]u8)(&r)[:44])
	clk[0] = chr.Chr_Clock_32{external_t = 512, eligible_t = 300, committed_t = 256, rejected_t = 44}
	clk[1] = chr.Chr_Clock_32{external_t = 512, eligible_t = 256, committed_t = 256, rejected_t = 0}
	for i in 0 ..< 8 { snap[i] = 0xCAFE_0000_0000_0000 + u64(i * 131) }
	return
}

main :: proc() {
	args := os.args
	if len(args) >= 4 && (args[1] == "--cold-write" || args[1] == "--cold-verify" || args[1] == "--cold-tamper") {
		hz, ok := strconv.parse_u64(args[3]); if !ok { os.exit(2) }
		m, r, clk, snap := build_cold_fixture()
		if args[1] == "--cold-write" {
			res := chr.chr_cold_write(args[2], &m, &r, &clk, &snap, u32(hz))
			if !res.ok { os.exit(3) }
			fmt.printf("COLD_WRITE_OK H=%d abi=0x%08x inc_w=%d digest=%s\n", res.horizon, res.envelope_abi, res.incarnation_written, string(res.digest_hex[:16]))
			os.exit(0)
		} else if args[1] == "--cold-verify" {
			res := chr.chr_cold_verify(args[2], &m, &r, &clk, &snap, u32(hz))
			if !res.ok { os.exit(4) }
			fmt.printf("COLD_VERIFY_OK H=%d inc_r=%d reopen_bytes=%d sha_checks=%d handles=%d digest=%s\n", res.horizon, res.incarnation_reopened, res.reopen_payload_bytes, res.reopen_payload_sha_checks, res.max_live_handles, string(res.digest_hex[:16]))
			os.exit(0)
		} else {
			bad_s := snap; bad_s[2] ~= 1
			res := chr.chr_cold_verify(args[2], &m, &r, &clk, &bad_s, u32(hz))
			if res.ok { os.exit(5) }
			fmt.printf("COLD_TAMPER_CAUGHT H=%d state_ok=%v\n", hz, res.state_ok)
			os.exit(0)
		}
	}

	out_dir := args[1] if len(args) >= 2 else "."
	if !os.exists(out_dir) { _ = os.make_directory_all(out_dir) }

	// 1. C03 Global VdC periodic aliasing negative control vs Committed VdC vs 2s-Comp Conserved (even_only, m0=400, T=2048!)
	m_gvdc: i32 = 400; m_cvdc: i32 = 400; c_clk: u64 = 0; m_res: i32 = 400; r_res: i32 = 512
	for tick := u64(0); tick < 2048; tick += 1 {
		if (tick & 1) == 0 {
			m_gvdc -= (m_gvdc + i32(chr.chr_vdc_bits(tick, 10))) >> 10
			m_cvdc -= (m_cvdc + i32(chr.chr_vdc_bits(c_clk, 10))) >> 10
			c_clk += 1
			d := r_res - m_res
			m_res += d >> 10
			r_res = d & 1023
		}
	}

	// 2. C04 Conserved residual decay conservation identity check (D*sum(d) == sum(s) + r0 - rT)
	s_c: i32 = 400; r_c: i32 = 512; r0_c := r_c
	sum_d: i64 = 0; sum_s: i64 = 0
	for _ in 0 ..< 2048 {
		sum_s += i64(s_c)
		d := r_c - s_c
		q := d >> 10
		sum_d += i64(-q) // decayed magnitude = -q
		r_c = d & 1023
		s_c += q
	}
	cons_ok := (i64(1024) * sum_d == sum_s + i64(r_c - r0_c))

	// 3. C05 Transactional ROTATE_LIFT 256 fwd + 256 inv (p=2, O(a^4))
	rng := chr.chr_rng_seed(1337)
	re0: [64]i32; im0: [64]i32
	for i in 0 ..< 48 { re0[i] = chr.chr_rng_range_i32(&rng, -280, 280); im0[i] = chr.chr_rng_range_i32(&rng, -280, 280) }
	hi_r := [16]i32{500,-500,490,-490,511,-511,450,450,-450,-450,480,-480,511,0,0,511}
	hi_i := [16]i32{200,-200,-250,250,-511,511,450,-450,450,-450,300,-300,-100,511,-511,511}
	for i in 0 ..< 16 { re0[48 + i] = hi_r[i]; im0[48 + i] = hi_i[i] }
	re_b: [chr.CHR_K]u64; im_b: [chr.CHR_K]u64
	chr.chr_encode_lanes(re0, re_b[:]); chr.chr_encode_lanes(im0, im_b[:])
	ovf_hist: [256]u64
	tot_ovf: u32 = 0; safe_ovf: u32 = 0
	for s in 0 ..< 256 {
		re_b, im_b, ovf_hist[s] = chr.chr_rotate_lift_tx(re_b, im_b, 2, chr.CHR_MASK64, false, 4)
		tot_ovf += u32(chr.chr_pop64(ovf_hist[s]))
		safe_ovf += u32(chr.chr_pop64(ovf_hist[s] & ((u64(1) << 48) - 1)))
	}
	for s := 255; s >= 0; s -= 1 {
		re_b, im_b, _ = chr.chr_rotate_lift_tx(re_b, im_b, 2, ~ovf_hist[s], true, 4)
	}
	re_rt := chr.chr_decode_signed(re_b[:]); im_rt := chr.chr_decode_signed(im_b[:])
	rt_errs: u32 = 0
	for i in 0 ..< 64 { if re_rt[i] != re0[i] || im_rt[i] != im0[i] { rt_errs += 1 } }

	// 4. C02 ROBDD hillclimb compiler (200 random 6-var LUTs, exhaustive 64/64 verify!)
	rng_r := chr.chr_rng_seed(2026)
	robdd_ok: u32 = 0; sum_ops_fix: u64 = 0; sum_ops_hc: u64 = 0
	for _ in 0 ..< 200 {
		lut := chr.chr_rng_u64(&rng_r)
		pf := chr.chr_robdd_compile(lut, [6]u8{0,1,2,3,4,5})
		ph := chr.chr_robdd_compile_hillclimb(lut)
		if chr.chr_eval_pins6(&ph, chr.CHR_VAR_MASK) == lut { robdd_ok += 1 }
		sum_ops_fix += u64(pf.basic_ops)
		sum_ops_hc += u64(ph.basic_ops)
	}

	// 5. C06/C07 Multi-faculty automaton (256 ticks x 64 lanes + trapezoidal + ROBDD gates)
	pw := chr.chr_robdd_compile_hillclimb(chr.CHR_VAR_MASK[0] & (~chr.CHR_VAR_MASK[4])) // IN_A & ~ACTIVE
	pd := chr.chr_robdd_compile_hillclimb(chr.CHR_VAR_MASK[2] & (~chr.CHR_VAR_MASK[1])) // POS & ~IN_B
	Re_m: [chr.CHR_K]u64; Im_m: [chr.CHR_K]u64; Res_m: [chr.CHR_RES_K]u64; U_prev: [chr.CHR_K]u64; th: [chr.CHR_K]u64
	init_im: [64]i32; init_res: [64]i32; s_re: [64]i32; s_im: [64]i32; s_res: [64]i32; s_up: [64]i32
	for i in 0 ..< 64 {
		init_im[i] = 120 if (i >= 16 && i < 32) else 0
		init_res[i] = 512
		s_im[i] = init_im[i]; s_res[i] = 512
	}
	chr.chr_encode_lanes(init_im, Im_m[:]); chr.chr_encode_lanes(init_res, Res_m[:])
	chr.chr_splat_const(150, th[:])
	prev_act: u64 = 0; s_pact: u64 = 0
	auto_mm: u32 = 0; cross_tot: u32 = 0
	rng_a := chr.chr_rng_seed(0xC006)
	for _ in 0 ..< 256 {
		uv: [64]i32
		for i in 0 ..< 64 { uv[i] = chr.chr_rng_range_i32(&rng_a, -40, 220) }
		uc: [chr.CHR_K]u64; chr.chr_encode_lanes(uv, uc[:])
		ut := chr.chr_trap_avg(uc, U_prev)
		ia := chr.chr_rng_u64(&rng_a); ib := chr.chr_rng_u64(&rng_a)
		pr := chr.chr_state_preds(Re_m, Im_m, prev_act, th)
		cross_tot += u32(chr.chr_pop64(pr.cross))
		pins := [6]u64{ia, ib, pr.pos, pr.zero, pr.active, pr.phase}
		wm := chr.chr_eval_pins6(&pw, pins)
		dm := chr.chr_eval_pins6(&pd, pins)
		rm := pr.phase & (((u64(1) << 32) - 1) ~ ((u64(1) << 16) - 1))
		re_add := chr.chr_add_sat_10(Re_m, ut)
		chr.chr_mux_planes(Re_m[:], re_add[:], wm, Re_m[:])
		Re_m, Res_m = chr.chr_decay_conserved_2s(Re_m, Res_m, dm)
		Re_m, Im_m, _ = chr.chr_rotate_lift_tx(Re_m, Im_m, 3, rm, false, 4)
		prev_act = pr.active; U_prev = uc
		_ = s_pact; s_pact = pr.active

		for i in 0 ..< 64 {
			utr := (uv[i] + s_up[i]) >> 1
			pos_i := s_re[i] > 0
			abs_i := -s_re[i] if s_re[i] < 0 else s_re[i]
			act_i := abs_i >= 150
			ph_i  := s_im[i] >= 0
			wm_i := (((ia >> uint(i)) & 1) != 0) && !act_i
			dm_i := pos_i && (((ib >> uint(i)) & 1) == 0)
			rm_i := ph_i && i >= 16 && i < 32
			if wm_i {
				nv := s_re[i] + utr
				if nv > 511 { nv = 511 }; if nv < -511 { nv = -511 }
				s_re[i] = nv
			}
			if dm_i {
				dd := s_res[i] - s_re[i]
				s_re[i] += dd >> 10
				s_res[i] = dd & 1023
			}
			if rm_i {
				x := s_re[i]; y := s_im[i]
				x = x - sym_nearest_scalar(y, 3)
				y = y + sym_nearest_scalar(x, 2) - sym_nearest_scalar(x, 8)
				x = x - sym_nearest_scalar(y, 3)
				if x >= -511 && x <= 511 && y >= -511 && y <= 511 { s_re[i] = x; s_im[i] = y }
			}
			s_up[i] = uv[i]
		}
		gr := chr.chr_decode_signed(Re_m[:]); gi := chr.chr_decode_signed(Im_m[:]); gs := chr.chr_decode_unsigned(Res_m[:])
		for i in 0 ..< 64 { if gr[i] != s_re[i] || gi[i] != s_im[i] || gs[i] != s_res[i] { auto_mm += 1 } }
	}

	// 6. C08 Native adder benchmarks (RCA vs BK vs KS, 200,000 calls = 12.8M lane-adds!)
	pa: [chr.CHR_K]u64; pb: [chr.CHR_K]u64; po: [chr.CHR_K]u64
	chr.chr_encode_lanes(re0, pa[:]); chr.chr_encode_lanes(im0, pb[:])
	ITERS :: 200000
	t0 := time.now(); s0: u64 = 0
	for i in 0 ..< ITERS { pa[0] ~= u64(i); s0 ~= chr.chr_add_rca(pa[:], pb[:], 0, po[:]) ~ po[9] }
	ns_rca := u64(time.duration_nanoseconds(time.since(t0)))
	t1 := time.now(); s1: u64 = 0
	for i in 0 ..< ITERS { pa[0] ~= u64(i); s1 ~= chr.chr_add_bk(pa[:], pb[:], po[:]) ~ po[9] }
	ns_bk := u64(time.duration_nanoseconds(time.since(t1)))
	t2 := time.now(); s2: u64 = 0
	for i in 0 ..< ITERS { pa[0] ~= u64(i); s2 ~= chr.chr_add_ks(pa[:], pb[:], po[:]) ~ po[9] }
	ns_ks := u64(time.duration_nanoseconds(time.since(t2)))

	// Deterministic receipt
	sb := strings.builder_make(); defer strings.builder_destroy(&sb)
	strings.write_string(&sb, "{\n")
	strings.write_string(&sb, "  \"schema\": \"chronocyte-a001-receipt-v1\",\n")
	strings.write_string(&sb, "  \"campaign\": \"chronocyte-a001\",\n")
	strings.write_string(&sb, "  \"authority\": \"proposed\",\n")
	strings.write_string(&sb, "  \"scientific_qualification\": \"HOLD\",\n")
	strings.write_string(&sb, "  \"review_kind\": \"ai_only_self_audit\",\n")
	strings.write_string(&sb, "  \"zero_float_mul_div_free\": true,\n")
	strings.write_string(&sb, "  \"ocellus_slots_used\": 0,\n")
	fmt.sbprintf(&sb, "  \"profiles_bytes\": {{\"compact\": %d, \"conserved\": %d, \"conserved_trap\": %d, \"clock\": %d}},\n", size_of(chr.Chr_Compact_168), size_of(chr.Chr_Conserved_328), size_of(chr.Chr_Conserved_Trap_408), size_of(chr.Chr_Clock_32))
	fmt.sbprintf(&sb, "  \"clock_even_aliasing_m400_t2048\": {{\"gvdc\": %d, \"cvdc\": %d, \"res2s\": %d}},\n", m_gvdc, m_cvdc, m_res)
	fmt.sbprintf(&sb, "  \"conservation_identity_ok\": %v,\n", cons_ok)
	fmt.sbprintf(&sb, "  \"lift_256_o4\": {{\"safe_ovf\": %d, \"boundary_ovf\": %d, \"roundtrip_errs\": %d}},\n", safe_ovf, tot_ovf, rt_errs)
	fmt.sbprintf(&sb, "  \"robdd_200\": {{\"exact_64_64\": %d, \"fixed_mean_ops_x10\": %d, \"hc_mean_ops_x10\": %d}},\n", robdd_ok, (sum_ops_fix*10)/200, (sum_ops_hc*10)/200)
	fmt.sbprintf(&sb, "  \"automaton_256x64\": {{\"mismatches\": %d, \"cross_events\": %d}}\n", auto_mm, cross_tot)
	strings.write_string(&sb, "}\n")
	_ = os.write_entire_file(fmt.tprintf("%s\\CHR-A001-RECEIPT.json", out_dir), transmute([]u8)strings.to_string(sb))

	bsb := strings.builder_make(); defer strings.builder_destroy(&bsb)
	fmt.sbprintf(&bsb, "adder,calls,lane_adds,elapsed_ns,sink\n")
	fmt.sbprintf(&bsb, "RCA,%d,%d,%d,%d\n", ITERS, ITERS*64, ns_rca, s0 & 0xFFFF)
	fmt.sbprintf(&bsb, "BrentKung,%d,%d,%d,%d\n", ITERS, ITERS*64, ns_bk, s1 & 0xFFFF)
	fmt.sbprintf(&bsb, "KoggeStone,%d,%d,%d,%d\n", ITERS, ITERS*64, ns_ks, s2 & 0xFFFF)
	_ = os.write_entire_file(fmt.tprintf("%s\\CHR-A001-BENCH.csv", out_dir), transmute([]u8)strings.to_string(bsb))
	fmt.printf("CHR_A001_DONE cons=%v gvdc=%d cvdc=%d res=%d lift_rt=%d(ovf=%d) robdd=%d/200 auto_mm=%d rca/bk/ks=%d/%d/%d\n",
		cons_ok, m_gvdc, m_cvdc, m_res, rt_errs, tot_ovf, robdd_ok, auto_mm, ns_rca, ns_bk, ns_ks)
}
