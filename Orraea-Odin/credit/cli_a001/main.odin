package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import crd "../src"

DX_Sample :: struct { x: [12]i32, y: int }

make_dx :: proc(r: ^crd.Crd_Rng, n: int, shift: int) -> []DX_Sample {
	out := make([]DX_Sample, n)
	for i in 0 ..< n {
		a := crd.crd_rng_choice_pm1(r); b := crd.crd_rng_choice_pm1(r)
		c := crd.crd_rng_choice_pm1(r); d := crd.crd_rng_choice_pm1(r)
		y := ((1 if a != b else 0) + (2 if c != d else 0) + shift) & 3
		out[i].x = [12]i32{a, a, b, b, c, c, d, d, crd.crd_rng_choice_pm1(r), crd.crd_rng_choice_pm1(r), crd.crd_rng_choice_pm1(r), crd.crd_rng_choice_pm1(r)}
		out[i].y = y
	}
	return out
}

make_shared_task :: proc(r: ^crd.Crd_Rng, pa, pb, n: int) -> []DX_Sample {
	out := make([]DX_Sample, n)
	for i in 0 ..< n {
		for j in 0 ..< 12 { out[i].x[j] = crd.crd_rng_choice_pm1(r) }
		a := crd.crd_rng_choice_pm1(r); b := crd.crd_rng_choice_pm1(r)
		out[i].x[pa] = a; out[i].x[pa + 1] = a; out[i].x[pb] = b; out[i].x[pb + 1] = b
		out[i].y = 1 if a != b else 0
	}
	return out
}

run_idfa_dx :: proc(tr, te: []DX_Sample, noise_pct: int, seed: u64) -> (ok_cnt: int, last_skip_bp: int) {
	D :: 12; H :: 48; C :: 4
	r := crd.crd_rng_seed(seed)
	t_hi: i32 = 24; t_lo: i32 = 12; m_cap: i32 = 64
	W1: [H * D]i8; M1: [H * D]i8; W2: [C * H]i8; M2: [C * H]i8
	b1: [H]i32; mb1: [H]i8; b2: [C]i32; mb2: [C]i8
	B_fb: [H * C]i8; st1: [H * D]u8; st2: [C * H]u8; sb1: [H]u8; sb2: [C]u8; ust: [H]u8
	for idx in 0 ..< H * D {
		m := crd.crd_rng_range_i32(&r, -t_hi, t_hi); M1[idx] = i8(m)
		W1[idx] = 1 if m >= t_hi else (-1 if m <= -t_hi else 0)
	}
	for i in 0 ..< H {
		B_fb[i * C + (i % C)] = 1
		B_fb[i * C + ((i + 1 + (i / C) % (C - 1)) % C)] = -1
	}
	hb: [H]i32; zb: [C]i32; clk: u32 = 0; calm: u32 = 0
	last_u := 0
	ord: [256]int
	for i in 0 ..< len(tr) { ord[i] = i }
	for _ in 0 ..< 40 {
		for i := len(tr) - 1; i > 0; i -= 1 {
			j := int(crd.crd_rng_u64(&r) % u64(i + 1))
			ord[i], ord[j] = ord[j], ord[i]
		}
		ep_u := 0
		for ii in 0 ..< len(tr) {
			s := tr[ord[ii]]
			yo := s.y
			if noise_pct > 0 && int(crd.crd_rng_u64(&r) % 100) < noise_pct {
				yo = (yo + 1 + int(crd.crd_rng_u64(&r) % 3)) & 3
			}
			_, du := crd.crd_idfa_step_v2(s.x[:], yo, W1[:], M1[:], b1[:], mb1[:], W2[:], M2[:], b2[:], mb2[:], B_fb[:],
				st1[:], st2[:], sb1[:], sb2[:], ust[:], 12, t_hi, t_lo, m_cap, &clk, &calm, false, 16, 12, 26, hb[:], zb[:])
			if du { ep_u += 1 }
		}
		last_u = ep_u
	}
	for s in te {
		sx := s.x
		crd.crd_mlp2_forward(sx[:], W1[:], b1[:], W2[:], b2[:], hb[:], zb[:])
		p := 0; for k in 1 ..< C { if zb[k] > zb[p] { p = k } }
		if p == s.y { ok_cnt += 1 }
	}
	last_skip_bp = ((len(tr) - last_u) * 10000) / len(tr)
	return
}

run_iff_dx :: proc(tr, te: []DX_Sample, use_rms: bool, hard_neg: bool, seed: u64) -> (joint_ok: int, dir_ok: int) {
	D_IN :: 16; H :: 64
	r := crd.crd_rng_seed(seed)
	t_hi: i32 = 20; t_lo: i32 = 10; m_cap: i32 = 64
	W1: [H * D_IN]i8; M1: [H * D_IN]i8; W2: [H * H]i8; M2: [H * H]i8
	b1: [H]i32; mb1: [H]i8; b2: [H]i32; mb2: [H]i8
	for i in 0 ..< H * D_IN { m := crd.crd_rng_range_i32(&r, -t_hi, t_hi); M1[i] = i8(m); W1[i] = 1 if m >= t_hi else (-1 if m <= -t_hi else 0) }
	for i in 0 ..< H * H    { m := crd.crd_rng_range_i32(&r, -t_hi, t_hi); M2[i] = i8(m); W2[i] = 1 if m >= t_hi else (-1 if m <= -t_hi else 0) }
	enc :: #force_inline proc "contextless" (x: [12]i32, c: int, out: ^[16]i32) {
		for j in 0 ..< 12 { out[j] = x[j] }
		for k in 0 ..< 4 { out[12 + k] = 2 if k == c else -2 }
	}
	xa: [16]i32; h1: [H]i32; h1q: [H]i32; h1n: [H]i32; h2: [H]i32
	ord: [256]int; for i in 0 ..< len(tr) { ord[i] = i }
	for _ in 0 ..< 35 {
		for i := len(tr) - 1; i > 0; i -= 1 { j := int(crd.crd_rng_u64(&r) % u64(i + 1)); ord[i], ord[j] = ord[j], ord[i] }
		for ii in 0 ..< len(tr) {
			s := tr[ord[ii]]
			yn := (s.y + 1 + int(crd.crd_rng_u64(&r) % 3)) & 3
			if hard_neg {
				bg: i64 = -1
				for c in 0 ..< 4 {
					if c == s.y { continue }
					enc(s.x, c, &xa)
					gc := crd.crd_iff_forward_goodness(xa[:], W1[:], b1[:], h1[:])
					if gc > bg { bg = gc; yn = c }
				}
			}
			lbs := [2]int{s.y, yn}; ips := [2]bool{true, false}
			for pi in 0 ..< 2 {
				enc(s.x, lbs[pi], &xa)
				_, _ = crd.crd_iff_update_v2(xa[:], ips[pi], W1[:], M1[:], b1[:], mb1[:], 900, 150, 1, 4, t_hi, t_lo, m_cap, h1[:])
				if use_rms {
					crd.crd_rmsnorm_unit_q6(h1[:], 6, h1q[:])
					for i in 0 ..< H { h1n[i] = i32(crd.crd_rshift_sym(i64(h1q[i]), 3)) }
					_, _ = crd.crd_iff_update_v2(h1n[:], ips[pi], W2[:], M2[:], b2[:], mb2[:], 40000, 6000, 4, 16, t_hi, t_lo, m_cap, h2[:])
				} else {
					_, _ = crd.crd_iff_update_v2(h1[:], ips[pi], W2[:], M2[:], b2[:], mb2[:], 40000, 6000, 4, 16, t_hi, t_lo, m_cap, h2[:])
				}
			}
		}
	}
	for s in te {
		bj: i64 = -1; bjc := 0; bd: i64 = -1; bdc := 0
		for c in 0 ..< 4 {
			enc(s.x, c, &xa)
			g1 := crd.crd_iff_forward_goodness(xa[:], W1[:], b1[:], h1[:])
			crd.crd_rmsnorm_unit_q6(h1[:], 6, h1q[:])
			for i in 0 ..< H { h1n[i] = i32(crd.crd_rshift_sym(i64(h1q[i]), 3)) }
			g2r := crd.crd_iff_forward_goodness(h1n[:] if use_rms else h1[:], W2[:], b2[:], h2[:])
			g2d := crd.crd_iff_forward_goodness(h1n[:], W2[:], b2[:], h2[:])
			scj := (g1 << 5) + g2r
			if scj > bj { bj = scj; bjc = c }
			if g2d > bd { bd = g2d; bdc = c }
		}
		if bjc == s.y { joint_ok += 1 }
		if bdc == s.y { dir_ok += 1 }
	}
	return
}

run_lc4_shared :: proc(online_meta: bool, seeds: int) -> (a1_bp, a2_bp, b2_bp, c3_bp: int) {
	a1 := 0; a2 := 0; b2_ok := 0; c3 := 0
	for sd in 0 ..< seeds {
		r := crd.crd_rng_seed(u64(700 + sd))
		tAtr := make_shared_task(&r, 0, 2, 128); defer delete(tAtr)
		tAte := make_shared_task(&r, 0, 2, 128); defer delete(tAte)
		tBtr := make_shared_task(&r, 4, 6, 128); defer delete(tBtr)
		tBte := make_shared_task(&r, 4, 6, 128); defer delete(tBte)
		tCtr := make_shared_task(&r, 8, 10, 128); defer delete(tCtr)
		tCte := make_shared_task(&r, 8, 10, 128); defer delete(tCte)
		D :: 12; H :: 48; C :: 2; th: i32 = 20
		W1: [H * D]i8; M1: [H * D]i8; W2: [C * H]i8; M2: [C * H]i8
		b1: [H]i32; mb1: [H]i8; sb1: [H]u8; b2: [C]i32; mb2: [C]i8; sb2: [C]u8
		st1: [H * D]u8; st2: [C * H]u8; ust: [H]u8; B: [H * C]i8
		for i in 0 ..< H * D { m := crd.crd_rng_range_i32(&r, -th, th); M1[i] = i8(m); W1[i] = 1 if m >= th else (-1 if m <= -th else 0) }
		for i in 0 ..< H { if (i & 1) == 0 { B[i*2] = 1; B[i*2+1] = -1 } else { B[i*2] = -1; B[i*2+1] = 1 } }
		clk: u32 = 0; calm: u32 = 0; hb: [H]i32; zb: [C]i32; ord: [128]int
		for i in 0 ..< 128 { ord[i] = i }
		ev :: proc(ds: []DX_Sample, W1, W2: []i8, b1, b2, hb, zb: []i32) -> int {
			ok := 0
			for s in ds {
				sx := s.x
				crd.crd_mlp2_forward(sx[:], W1, b1, W2, b2, hb, zb)
				if (1 if zb[1] > zb[0] else 0) == s.y { ok += 1 }
			}
			return ok
		}
		ph := proc(ds: []DX_Sample, r: ^crd.Crd_Rng, ord: ^[128]int, W1, M1, W2, M2, mb1, mb2, B: []i8, b1, b2, hb, zb: []i32, st1, st2, sb1, sb2, ust: []u8, clk, calm: ^u32, om: bool) {
			for _ in 0 ..< 35 {
				for i := 127; i > 0; i -= 1 { j := int(crd.crd_rng_u64(r) % u64(i + 1)); ord[i], ord[j] = ord[j], ord[i] }
				for ii in 0 ..< 128 {
					s := ds[ord[ii]]
					_, _ = crd.crd_idfa_step_v2(s.x[:], s.y, W1, M1, b1, mb1, W2, M2, b2, mb2, B, st1, st2, sb1, sb2, ust, 10, 20, 10, 64, clk, calm, om, 16, 12, 26, hb, zb)
				}
			}
		}
		ph(tAtr, &r, &ord, W1[:], M1[:], W2[:], M2[:], mb1[:], mb2[:], B[:], b1[:], b2[:], hb[:], zb[:], st1[:], st2[:], sb1[:], sb2[:], ust[:], &clk, &calm, online_meta)
		a1 += ev(tAte, W1[:], W2[:], b1[:], b2[:], hb[:], zb[:])
		ph(tBtr, &r, &ord, W1[:], M1[:], W2[:], M2[:], mb1[:], mb2[:], B[:], b1[:], b2[:], hb[:], zb[:], st1[:], st2[:], sb1[:], sb2[:], ust[:], &clk, &calm, online_meta)
		a2 += ev(tAte, W1[:], W2[:], b1[:], b2[:], hb[:], zb[:]); b2_ok += ev(tBte, W1[:], W2[:], b1[:], b2[:], hb[:], zb[:])
		ph(tCtr, &r, &ord, W1[:], M1[:], W2[:], M2[:], mb1[:], mb2[:], B[:], b1[:], b2[:], hb[:], zb[:], st1[:], st2[:], sb1[:], sb2[:], ust[:], &clk, &calm, online_meta)
		c3 += ev(tCte, W1[:], W2[:], b1[:], b2[:], hb[:], zb[:])
	}
	tot := seeds * 128
	return (a1*10000)/tot, (a2*10000)/tot, (b2_ok*10000)/tot, (c3*10000)/tot
}

build_cold_fixture :: proc() -> (m: crd.Crd_Mother_64, r: crd.Crd_Receipt_64, st: crd.Crd_State_64, snap: [8]u64) {
	m = crd.crd_make_mother()
	r = crd.Crd_Receipt_64{
		magic_ver = crd.CRD_MAGIC, belnap = crd.CRD_BELNAP_TRUE,
		idfa_clean_ok = 240, idfa_noise10_ok = 243, iff_joint_ok = 233, iff_dir_ok = 236,
		ipc_init_err = 9939, ipc_final_err = 6345, pins6_clean_25 = 64, pins6_writes_25 = 32,
		lc4_a_ret_bp = 8290, lc4_b_bp = 9790, lc4_c_bp = 9460,
	}
	r.checksum_crc32 = crd.crd_crc32_bytes(([^]u8)(&r)[:44])
	st = crd.Crd_State_64{vdc_clk = 1024, calm_streak = 24, stiff_units = 26, pins6_lut64 = 0x55AA_33CC_0F0F_F0F0, rng_state = 0x2026_1222}
	for i in 0 ..< 8 { snap[i] = 0x4352_0000_0000_0000 + u64(i * 199) }
	return
}

main :: proc() {
	args := os.args
	if len(args) >= 4 && (args[1] == "--cold-write" || args[1] == "--cold-verify" || args[1] == "--cold-tamper") {
		hz, ok := strconv.parse_u64(args[3]); if !ok { os.exit(2) }
		m, r, st, snap := build_cold_fixture()
		if args[1] == "--cold-write" {
			res := crd.crd_cold_write(args[2], &m, &r, &st, &snap, u32(hz))
			if !res.ok { os.exit(3) }
			fmt.printf("COLD_WRITE_OK H=%d abi=0x%08x inc_w=%d digest=%s\n", res.horizon, res.envelope_abi, res.incarnation_written, string(res.digest_hex[:16]))
			os.exit(0)
		} else if args[1] == "--cold-verify" {
			res := crd.crd_cold_verify(args[2], &m, &r, &st, &snap, u32(hz))
			if !res.ok { os.exit(4) }
			fmt.printf("COLD_VERIFY_OK H=%d inc_r=%d reopen_bytes=%d sha_checks=%d handles=%d digest=%s\n", res.horizon, res.incarnation_reopened, res.reopen_payload_bytes, res.reopen_payload_sha_checks, res.max_live_handles, string(res.digest_hex[:16]))
			os.exit(0)
		} else {
			bad_s := snap; bad_s[5] ~= 1
			res := crd.crd_cold_verify(args[2], &m, &r, &st, &bad_s, u32(hz))
			if res.ok { os.exit(5) }
			fmt.printf("COLD_TAMPER_CAUGHT H=%d snap_ok=%v\n", hz, res.snap_ok)
			os.exit(0)
		}
	}

	out_dir := args[1] if len(args) >= 2 else "."
	if !os.exists(out_dir) { _ = os.make_directory_all(out_dir) }
	rng := crd.crd_rng_seed(20261222)
	tr_dx := make_dx(&rng, 256, 0); defer delete(tr_dx)
	te_dx := make_dx(&rng, 256, 0); defer delete(te_dx)

	t0 := time.now()
	idfa0, sk0 := run_idfa_dx(tr_dx, te_dx, 0, 42)
	idfa10, _  := run_idfa_dx(tr_dx, te_dx, 10, 42)
	iff_nr_j, iff_nr_d := run_iff_dx(tr_dx, te_dx, false, false, 7)
	iff_rm_j, iff_rm_d := run_iff_dx(tr_dx, te_dx, true, false, 7)
	ns_lc1 := u64(time.duration_nanoseconds(time.since(t0)))

	// LC2: Zero-Div Gauss-Seidel iPC (8->12->16 Lin + 0 mono violations!)
	rpc := crd.crd_rng_seed(2026)
	D2 :: 8; D1 :: 12; D0 :: 16
	W2t: [D1*D2]i8; W1t: [D0*D1]i8; W2: [D1*D2]i8; M2: [D1*D2]i8; W1: [D0*D1]i8; M1: [D0*D1]i8
	for i in 0 ..< D1*D2 { W2t[i] = i8(crd.crd_rng_range_i32(&rpc, -1, 1)); m := crd.crd_rng_range_i32(&rpc, -24, 24); M2[i] = i8(m); W2[i] = 1 if m >= 24 else (-1 if m <= -24 else 0) }
	for i in 0 ..< D0*D1 { W1t[i] = i8(crd.crd_rng_range_i32(&rpc, -1, 1)); m := crd.crd_rng_range_i32(&rpc, -24, 24); M1[i] = i8(m); W1[i] = 1 if m >= 24 else (-1 if m <= -24 else 0) }
	z2p: [48][D2]i32; x0p: [48][D0]i32
	for pi in 0 ..< 48 {
		for k in 0 ..< D2 { z2p[pi][k] = -3 if (crd.crd_rng_u64(&rpc) & 1) != 0 else 3 }
		x1t: [D1]i32
		for i in 0 ..< D1 { for k in 0 ..< D2 { x1t[i] += i32(W2t[i*D2+k]) * z2p[pi][k] } }
		for j in 0 ..< D0 { for i in 0 ..< D1 { x0p[pi][j] += i32(W1t[j*D1+i]) * x1t[i] } }
	}
	p1b: [D1]i32; p1a: [D1]i32; x1b: [D1]i32; e0b: [D0]i32
	ipc_s: i64 = 0; ipc_e: i64 = 0; ipc_mv: u32 = 0
	for ep in 0 ..< 60 {
		ee: i64 = 0
		for pi in 0 ..< 48 {
			ie, _, mv := crd.crd_ipc_gauss_seidel_step(z2p[pi][:], x0p[pi][:], W2[:], M2[:], W1[:], M1[:], 6, false, 4, 24, 12, 64, p1b[:], p1a[:], x1b[:], e0b[:])
			ee += ie; ipc_mv += mv
		}
		if ep == 0 { ipc_s = ee }
		if ep == 59 { ipc_e = ee }
	}

	// LC3: PINS6 Dual-Sided i4 Schmitt vs Surprise-Only from 64/64 perfect init (8,192 ticks, 15% & 25% noise!)
	true_lut: u64 = 0
	for idx in u32(0) ..< 64 {
		b0 := idx & 1; b1 := (idx >> 1) & 1; b2 := (idx >> 2) & 1; b3 := (idx >> 3) & 1; b4 := (idx >> 4) & 1; b5 := (idx >> 5) & 1
		if (((b1 if b0 != 0 else b2) ~ (b3 & b4) ~ b5) != 0) { true_lut |= u64(1) << idx }
	}
	l_bug := true_lut; l_sch := true_lut; s_bug: crd.PINS6_Schmitt_32; s_sch: crd.PINS6_Schmitt_32
	for i in u32(0) ..< 64 { v: i32 = 7 if ((true_lut >> i) & 1) != 0 else -7; crd.crd_pins6_set_i4(&s_bug, i, v); crd.crd_pins6_set_i4(&s_sch, i, v) }
	wb := 0; ws := 0
	for _ in 0 ..< 8192 {
		a := u32(crd.crd_rng_u64(&rng) & 63)
		yo := ((true_lut >> a) & 1) ~ (1 if (crd.crd_rng_u64(&rng) % 100) < 15 else 0)
		fb, fs: bool
		l_bug, fb = crd.crd_pins6_surprise_only_bug(l_bug, &s_bug, a, yo); if fb { wb += 1 }
		l_sch, fs = crd.crd_pins6_schmitt_update(l_sch, &s_sch, a, yo); if fs { ws += 1 }
	}
	m_bug := 64 - pop64_local(l_bug ~ true_lut)
	m_sch := 64 - pop64_local(l_sch ~ true_lut)
	// Cold-start 25% noise
	lc25: u64 = 0; sc25: crd.PINS6_Schmitt_32; wc25 := 0
	for _ in 0 ..< 8192 {
		a := u32(crd.crd_rng_u64(&rng) & 63)
		yo := ((true_lut >> a) & 1) ~ (1 if (crd.crd_rng_u64(&rng) % 100) < 25 else 0)
		fc: bool; lc25, fc = crd.crd_pins6_schmitt_update(lc25, &sc25, a, yo); if fc { wc25 += 1 }
	}
	mc25 := 64 - pop64_local(lc25 ~ true_lut)

	// LC4: Hard 12-dim shared-input A->B->C (8 seeds, zero task oracle!)
	t1 := time.now()
	ua1, ua2, ub2, uc3 := run_lc4_shared(false, 8)
	ma1, ma2, mb2, mc3 := run_lc4_shared(true, 8)
	ns_lc4 := u64(time.duration_nanoseconds(time.since(t1)))

	sb := strings.builder_make(); defer strings.builder_destroy(&sb)
	strings.write_string(&sb, "{\n")
	strings.write_string(&sb, "  \"schema\": \"credit-a001-receipt-v1\",\n")
	strings.write_string(&sb, "  \"campaign\": \"credit-a001\",\n")
	strings.write_string(&sb, "  \"authority\": \"proposed\",\n")
	strings.write_string(&sb, "  \"scientific_qualification\": \"HOLD\",\n")
	strings.write_string(&sb, "  \"review_kind\": \"ai_only_self_audit\",\n")
	strings.write_string(&sb, "  \"zero_float\": true,\n")
	strings.write_string(&sb, "  \"zero_div_core\": true,\n")
	strings.write_string(&sb, "  \"ocellus_slots_used\": 0,\n")
	fmt.sbprintf(&sb, "  \"lc1_idfa_256\": {{\"clean_ok\": %d, \"last_skip_bp\": %d, \"noise10_ok\": %d}},\n", idfa0, sk0, idfa10)
	fmt.sbprintf(&sb, "  \"lc1_iff_256\": {{\"no_norm_joint\": %d, \"no_norm_dir\": %d, \"rms_joint\": %d, \"rms_dir\": %d}},\n", iff_nr_j, iff_nr_d, iff_rm_j, iff_rm_d)
	fmt.sbprintf(&sb, "  \"lc2_ipc_gs\": {{\"init_err\": %d, \"final_err\": %d, \"mono_viols\": %d}},\n", ipc_s, ipc_e, ipc_mv)
	fmt.sbprintf(&sb, "  \"lc3_pins6_8192\": {{\"perf15_bug_match\": %d, \"perf15_bug_writes\": %d, \"perf15_sch_match\": %d, \"perf15_sch_writes\": %d, \"cold25_sch_match\": %d, \"cold25_sch_writes\": %d}},\n",
		m_bug, wb, m_sch, ws, mc25, wc25)
	fmt.sbprintf(&sb, "  \"lc4_shared_abc_8seeds_bp\": {{\"uncons\": [%d,%d,%d,%d], \"meta_vdc\": [%d,%d,%d,%d]}}\n",
		ua1, ua2, ub2, uc3, ma1, ma2, mb2, mc3)
	strings.write_string(&sb, "}\n")
	_ = os.write_entire_file(fmt.tprintf("%s\\CRD-A001-RECEIPT.json", out_dir), transmute([]u8)strings.to_string(sb))

	bsb := strings.builder_make(); defer strings.builder_destroy(&bsb)
	fmt.sbprintf(&bsb, "suite,elapsed_ns\nlc1_idfa_and_iff,%d\nlc4_shared_8seeds_abc,%d\n", ns_lc1, ns_lc4)
	_ = os.write_entire_file(fmt.tprintf("%s\\CRD-A001-BENCH.csv", out_dir), transmute([]u8)strings.to_string(bsb))
	fmt.printf("CRD_A001_DONE idfa=%d/%d iff_rms=%d/%d ipc=%d->%d(mv=%d) pins=%d(%d)/%d(%d)/c25=%d lc4_A=%d->%d\n",
		idfa0, idfa10, iff_rm_j, iff_rm_d, ipc_s, ipc_e, ipc_mv, m_bug, wb, m_sch, ws, mc25, ua2, ma2)
}

pop64_local :: #force_inline proc "contextless" (x: u64) -> int {
	c := 0; v := x
	for v != 0 { v &= v - 1; c += 1 }
	return c
}
