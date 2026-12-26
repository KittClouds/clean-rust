package main

// ============================================================================
// CREDIT · credit-omega-v2 (Python Hillclimb Winners in Native Zero-Float Odin!)
//   Omega01: iFF + Hard-Negative Mining + Q6->Q3 RMSNorm (99.6% target!)
//   Omega02: DEEP 3-Layer Ternary iDFA (12->48->32->4, 98.0% target!)
//   Omega03: Witnessed-Outcome vs Self-Labeled Shift Collapse (LC5 real MLP!)
//   Omega04: High Fan-Out Gauss-Seidel iPC (8->16->48, mono_viols==0!)
// ============================================================================

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import crd "../src"

DX :: struct { x: [12]i32, y: int }

mk_dx :: proc(r: ^crd.Crd_Rng, n: int, shift: int) -> []DX {
	out := make([]DX, n)
	for i in 0 ..< n {
		a := crd.crd_rng_choice_pm1(r); b := crd.crd_rng_choice_pm1(r)
		c := crd.crd_rng_choice_pm1(r); d := crd.crd_rng_choice_pm1(r)
		out[i].x = [12]i32{a, a, b, b, c, c, d, d, crd.crd_rng_choice_pm1(r), crd.crd_rng_choice_pm1(r), crd.crd_rng_choice_pm1(r), crd.crd_rng_choice_pm1(r)}
		out[i].y = ((1 if a != b else 0) + (2 if c != d else 0) + shift) & 3
	}
	return out
}

// Omega01: iFF with Hard-Negative Class Mining!
run_iff_hn :: proc(tr, te: []DX, hard_neg: bool, seed: u64) -> (joint_ok, dir_ok: int) {
	D_IN :: 16; H :: 64; r := crd.crd_rng_seed(seed)
	th: i32 = 20; tl: i32 = 10; mc: i32 = 64
	W1: [H*D_IN]i8; M1: [H*D_IN]i8; W2: [H*H]i8; M2: [H*H]i8
	b1: [H]i32; mb1: [H]i8; b2: [H]i32; mb2: [H]i8
	for i in 0 ..< H*D_IN { m := crd.crd_rng_range_i32(&r, -th, th); M1[i] = i8(m); W1[i] = 1 if m >= th else (-1 if m <= -th else 0) }
	for i in 0 ..< H*H    { m := crd.crd_rng_range_i32(&r, -th, th); M2[i] = i8(m); W2[i] = 1 if m >= th else (-1 if m <= -th else 0) }
	enc :: #force_inline proc "contextless" (x: [12]i32, c: int, out: ^[16]i32) {
		for j in 0 ..< 12 { out[j] = x[j] }
		for k in 0 ..< 4 { out[12+k] = 2 if k == c else -2 }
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
				_, _ = crd.crd_iff_update_v2(xa[:], ips[pi], W1[:], M1[:], b1[:], mb1[:], 900, 150, 1, 4, th, tl, mc, h1[:])
				crd.crd_rmsnorm_unit_q6(h1[:], 6, h1q[:])
				for i in 0 ..< H { h1n[i] = i32(crd.crd_rshift_sym(i64(h1q[i]), 3)) }
				_, _ = crd.crd_iff_update_v2(h1n[:], ips[pi], W2[:], M2[:], b2[:], mb2[:], 40000, 6000, 4, 16, th, tl, mc, h2[:])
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
			g2 := crd.crd_iff_forward_goodness(h1n[:], W2[:], b2[:], h2[:])
			if (g1 << 5) + g2 > bj { bj = (g1 << 5) + g2; bjc = c }
			if g2 > bd { bd = g2; bdc = c }
		}
		if bjc == s.y { joint_ok += 1 }
		if bdc == s.y { dir_ok += 1 }
	}
	return
}

// Omega02: DEEP 3-Layer Ternary iDFA (12->48->32->4)!
run_deep3_idfa :: proc(tr, te: []DX, seed: u64) -> int {
	D :: 12; H1 :: 48; H2 :: 32; C :: 4; th: i32 = 24; tl: i32 = 12; mc: i32 = 64
	r := crd.crd_rng_seed(seed)
	W1: [H1*D]i8; M1: [H1*D]i8; W2: [H2*H1]i8; M2: [H2*H1]i8; W3: [C*H2]i8; M3: [C*H2]i8
	b1: [H1]i32; mb1: [H1]i8; b2: [H2]i32; mb2: [H2]i8; b3: [C]i32; mb3: [C]i8
	B1: [H1*C]i8; B2: [H2*C]i8
	for i in 0 ..< H1*D  { m := crd.crd_rng_range_i32(&r, -th, th); M1[i] = i8(m); W1[i] = 1 if m >= th else (-1 if m <= -th else 0) }
	for i in 0 ..< H2*H1 { m := crd.crd_rng_range_i32(&r, -th, th); M2[i] = i8(m); W2[i] = 1 if m >= th else (-1 if m <= -th else 0) }
	for i in 0 ..< H1 { B1[i*C + (i % C)] = 1; B1[i*C + ((i + 1 + (i/C)%(C-1)) % C)] = -1 }
	for i in 0 ..< H2 { B2[i*C + (i % C)] = 1; B2[i*C + ((i + 1 + (i/C)%(C-1)) % C)] = -1 }
	h1: [H1]i32; h2: [H2]i32; z: [C]i32
	fwd3 :: proc "contextless" (x: [D]i32, W1, W2, W3: []i8, b1, b2, b3, h1, h2, z: []i32) {
		for i in 0 ..< H1 { a := b1[i]; for j in 0 ..< D { w := W1[i*D+j]; if w == 1 { a += x[j] } else if w == -1 { a -= x[j] } }; h1[i] = a if a > 0 else 0 }
		for i in 0 ..< H2 { a := b2[i]; for j in 0 ..< H1 { w := W2[i*H1+j]; if w == 1 { a += h1[j] } else if w == -1 { a -= h1[j] } }; h2[i] = a if a > 0 else 0 }
		for k in 0 ..< C  { a := b3[k]; for j in 0 ..< H2 { w := W3[k*H2+j]; if w == 1 { a += h2[j] } else if w == -1 { a -= h2[j] } }; z[k] = a }
	}
	ord: [256]int; for i in 0 ..< len(tr) { ord[i] = i }
	for _ in 0 ..< 45 {
		for i := len(tr) - 1; i > 0; i -= 1 { j := int(crd.crd_rng_u64(&r) % u64(i + 1)); ord[i], ord[j] = ord[j], ord[i] }
		for ii in 0 ..< len(tr) {
			s := tr[ord[ii]]
			fwd3(s.x, W1[:], W2[:], W3[:], b1[:], b2[:], b3[:], h1[:], h2[:], z[:])
			kr := -1; zr := min(i32)
			for k in 0 ..< C { if k != s.y && z[k] > zr { zr = z[k]; kr = k } }
			if z[s.y] - zr >= 32 { continue }
			ks := [2]int{s.y, kr}; eks := [2]i32{1, -1}
			for ti in 0 ..< 2 {
				k := ks[ti]; ek := eks[ti]
				mb3[k] = i8(crd.crd_clamp(i32(mb3[k]) + ek, -mc, mc)); b3[k] = i32(crd.crd_rshift_sym(i64(mb3[k]), 2))
				for i in 0 ..< H2 { if h2[i] > 0 { idx := k*H2+i; W3[idx], M3[idx] = crd.crd_update_ternary_v2(W3[idx], M3[idx], ek*h2[i], 0, th, tl, mc, 0) } }
			}
			for i in 0 ..< H2 {
				if h2[i] <= 0 { continue }
				sd := crd.crd_sgn(i32(B2[i*C+s.y]) - i32(B2[i*C+kr])); if sd == 0 { continue }
				mb2[i] = i8(crd.crd_clamp(i32(mb2[i]) + sd, -32, 32)); b2[i] = crd.crd_clamp(i32(crd.crd_rshift_sym(i64(mb2[i]), 3)), -4, 4)
				for j in 0 ..< H1 { if h1[j] > 0 { idx := i*H1+j; W2[idx], M2[idx] = crd.crd_update_ternary_v2(W2[idx], M2[idx], sd*h1[j], 0, th, tl, mc, 0) } }
			}
			for i in 0 ..< H1 {
				if h1[i] <= 0 { continue }
				sd := crd.crd_sgn(i32(B1[i*C+s.y]) - i32(B1[i*C+kr])); if sd == 0 { continue }
				mb1[i] = i8(crd.crd_clamp(i32(mb1[i]) + sd, -32, 32)); b1[i] = crd.crd_clamp(i32(crd.crd_rshift_sym(i64(mb1[i]), 3)), -4, 4)
				for j in 0 ..< D { idx := i*D+j; W1[idx], M1[idx] = crd.crd_update_ternary_v2(W1[idx], M1[idx], sd*s.x[j]*2, 0, th, tl, mc, 0) }
			}
		}
	}
	ok := 0
	for s in te {
		fwd3(s.x, W1[:], W2[:], W3[:], b1[:], b2[:], b3[:], h1[:], h2[:], z[:])
		p := 0; for k in 1 ..< C { if z[k] > z[p] { p = k } }
		if p == s.y { ok += 1 }
	}
	return ok
}

// Omega03: LC5 real MLP shift collapse (self-labeled vs witnessed!)
run_lc5 :: proc(r_seed: u64) -> (pre_ok, self_new, self_cls, wit_new, wit_cls: int) {
	D :: 12; H :: 48; C :: 4; th: i32 = 24; tl: i32 = 12; mc: i32 = 64
	r := crd.crd_rng_seed(r_seed)
	tr0 := mk_dx(&r, 256, 0); defer delete(tr0)
	te0 := mk_dx(&r, 256, 0); defer delete(te0)
	tr1 := mk_dx(&r, 256, 1); defer delete(tr1)
	te1 := mk_dx(&r, 256, 1); defer delete(te1)
	W1: [H*D]i8; M1: [H*D]i8; W2: [C*H]i8; M2: [C*H]i8; b1: [H]i32; mb1: [H]i8; b2: [C]i32; mb2: [C]i8
	B: [H*C]i8; st1: [H*D]u8; st2: [C*H]u8; sb1: [H]u8; sb2: [C]u8; ust: [H]u8
	for i in 0 ..< H*D { m := crd.crd_rng_range_i32(&r, -th, th); M1[i] = i8(m); W1[i] = 1 if m >= th else (-1 if m <= -th else 0) }
	for i in 0 ..< H { B[i*C + (i % C)] = 1; B[i*C + ((i + 1 + (i/C)%(C-1)) % C)] = -1 }
	hb: [H]i32; zb: [C]i32; clk: u32 = 0; calm: u32 = 0
	for _ in 0 ..< 35 {
		for s in tr0 { sx := s.x; _, _ = crd.crd_idfa_step_v2(sx[:], s.y, W1[:], M1[:], b1[:], mb1[:], W2[:], M2[:], b2[:], mb2[:], B[:], st1[:], st2[:], sb1[:], sb2[:], ust[:], 12, th, tl, mc, &clk, &calm, false, 16, 12, 26, hb[:], zb[:]) }
	}
	for s in te0 { sx := s.x; crd.crd_mlp2_forward(sx[:], W1[:], b1[:], W2[:], b2[:], hb[:], zb[:]); p := 0; for k in 1 ..< C { if zb[k] > zb[p] { p = k } }; if p == s.y { pre_ok += 1 } }
	W1s := W1; M1s := M1; b1s := b1; mb1s := mb1; W2s := W2; M2s := M2; b2s := b2; mb2s := mb2
	W1w := W1; M1w := M1; b1w := b1; mb1w := mb1; W2w := W2; M2w := M2; b2w := b2; mb2w := mb2
	for _ in 0 ..< 30 {
		for s in tr1 {
			sx := s.x
			crd.crd_mlp2_forward(sx[:], W1s[:], b1s[:], W2s[:], b2s[:], hb[:], zb[:])
			yp := 0; for k in 1 ..< C { if zb[k] > zb[yp] { yp = k } }
			_, _ = crd.crd_idfa_step_v2(sx[:], yp, W1s[:], M1s[:], b1s[:], mb1s[:], W2s[:], M2s[:], b2s[:], mb2s[:], B[:], st1[:], st2[:], sb1[:], sb2[:], ust[:], 12, th, tl, mc, &clk, &calm, false, 16, 12, 26, hb[:], zb[:])
			_, _ = crd.crd_idfa_step_v2(sx[:], s.y, W1w[:], M1w[:], b1w[:], mb1w[:], W2w[:], M2w[:], b2w[:], mb2w[:], B[:], st1[:], st2[:], sb1[:], sb2[:], ust[:], 12, th, tl, mc, &clk, &calm, false, 16, 12, 26, hb[:], zb[:])
		}
	}
	sc_seen: [4]bool; wc_seen: [4]bool
	for s in te1 {
		sx := s.x
		crd.crd_mlp2_forward(sx[:], W1s[:], b1s[:], W2s[:], b2s[:], hb[:], zb[:]); ps := 0; for k in 1 ..< C { if zb[k] > zb[ps] { ps = k } }; sc_seen[ps] = true; if ps == s.y { self_new += 1 }
		crd.crd_mlp2_forward(sx[:], W1w[:], b1w[:], W2w[:], b2w[:], hb[:], zb[:]); pw := 0; for k in 1 ..< C { if zb[k] > zb[pw] { pw = k } }; wc_seen[pw] = true; if pw == s.y { wit_new += 1 }
	}
	for k in 0 ..< 4 { if sc_seen[k] { self_cls += 1 }; if wc_seen[k] { wit_cls += 1 } }
	return
}

main :: proc() {
	out_dir := os.args[1] if len(os.args) >= 2 else "."
	if !os.exists(out_dir) { _ = os.make_directory_all(out_dir) }
	rng := crd.crd_rng_seed(20261222)
	tr_dx := mk_dx(&rng, 256, 0); defer delete(tr_dx)
	te_dx := mk_dx(&rng, 256, 0); defer delete(te_dx)

	t0 := time.now()
	iff_rnd_j, iff_rnd_d := run_iff_hn(tr_dx, te_dx, false, 7)
	iff_hn_j, iff_hn_d   := run_iff_hn(tr_dx, te_dx, true, 7)
	ns_iff := u64(time.duration_nanoseconds(time.since(t0)))

	t1 := time.now()
	deep3_ok := run_deep3_idfa(tr_dx, te_dx, 42)
	ns_d3 := u64(time.duration_nanoseconds(time.since(t1)))

	pre, sn, sc, wn, wc := run_lc5(42)

	// Omega04: High fan-out Gauss-Seidel iPC (8->16->48, zero mono violations!)
	rpc := crd.crd_rng_seed(99)
	D2 :: 8; D1 :: 16; D0 :: 48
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
	ip_s: i64 = 0; ip_e: i64 = 0; ip_mv: u32 = 0
	for ep in 0 ..< 60 {
		ee: i64 = 0
		for pi in 0 ..< 48 {
			ie, _, mv := crd.crd_ipc_gauss_seidel_step(z2p[pi][:], x0p[pi][:], W2[:], M2[:], W1[:], M1[:], 6, false, 4, 24, 12, 64, p1b[:], p1a[:], x1b[:], e0b[:])
			ee += ie; ip_mv += mv
		}
		if ep == 0 { ip_s = ee }
		if ep == 59 { ip_e = ee }
	}

	sb := strings.builder_make(); defer strings.builder_destroy(&sb)
	strings.write_string(&sb, "{\n")
	strings.write_string(&sb, "  \"schema\": \"credit-omega-v2-receipt-v1\",\n")
	strings.write_string(&sb, "  \"campaign\": \"credit-omega-v2\",\n")
	strings.write_string(&sb, "  \"authority\": \"proposed\",\n")
	strings.write_string(&sb, "  \"scientific_qualification\": \"HOLD\",\n")
	strings.write_string(&sb, "  \"review_kind\": \"ai_only_self_audit\",\n")
	fmt.sbprintf(&sb, "  \"omega01_iff_hardneg_256\": {{\"rand_joint\": %d, \"rand_dir\": %d, \"hn_joint\": %d, \"hn_dir\": %d}},\n", iff_rnd_j, iff_rnd_d, iff_hn_j, iff_hn_d)
	fmt.sbprintf(&sb, "  \"omega02_deep3_idfa_256\": %d,\n", deep3_ok)
	fmt.sbprintf(&sb, "  \"omega03_lc5_shift_256\": {{\"pre\": %d, \"self_new\": %d, \"self_classes\": %d, \"wit_new\": %d, \"wit_classes\": %d}},\n", pre, sn, sc, wn, wc)
	fmt.sbprintf(&sb, "  \"omega04_ipc_gs_8_16_48\": {{\"init_err\": %d, \"final_err\": %d, \"mono_viols\": %d}}\n", ip_s, ip_e, ip_mv)
	strings.write_string(&sb, "}\n")
	_ = os.write_entire_file(fmt.tprintf("%s\\CRD-V2-RECEIPT.json", out_dir), transmute([]u8)strings.to_string(sb))

	bsb := strings.builder_make(); defer strings.builder_destroy(&bsb)
	fmt.sbprintf(&bsb, "suite,elapsed_ns\niff_rand_plus_hardneg,%d\ndeep3_idfa_45ep,%d\n", ns_iff, ns_d3)
	_ = os.write_entire_file(fmt.tprintf("%s\\CRD-V2-BENCH.csv", out_dir), transmute([]u8)strings.to_string(bsb))
	fmt.printf("CRD_V2_DONE iff_hn=%d/%d->%d/%d deep3=%d/256 lc5=self:%d(%d/4)_wit:%d(%d/4) ipc48=%d->%d(mv=%d)\n",
		iff_rnd_j, iff_rnd_d, iff_hn_j, iff_hn_d, deep3_ok, sn, sc, wn, wc, ip_s, ip_e, ip_mv)
}
