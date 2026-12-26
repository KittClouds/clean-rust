package main

import "core:fmt"
import "core:os"
import "core:strconv"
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

get_u16 :: #force_inline proc "contextless" (b: []u8, off: int) -> u16 {
	return u16(b[off]) | (u16(b[off + 1]) << 8)
}
get_i32 :: #force_inline proc "contextless" (b: []u8, off: int) -> i32 {
	return i32(u32(b[off]) | (u32(b[off + 1]) << 8) | (u32(b[off + 2]) << 16) | (u32(b[off + 3]) << 24))
}
get_u64 :: #force_inline proc "contextless" (b: []u8, off: int) -> u64 {
	v: u64 = 0
	for i in 0 ..< 8 { v |= u64(b[off + i]) << uint(i * 8) }
	return v
}

run_deep3_native :: proc(tr, te: []DX, seed: u64) -> int {
	th: i32 = 24
	r := crd.crd_rng_seed(seed)
	W1: [H1_N * D_IN]i8; M1: [H1_N * D_IN]i8
	W2: [H2_N * H1_N]i8; M2: [H2_N * H1_N]i8
	W3: [C_N * H2_N]i8;  M3: [C_N * H2_N]i8
	b1: [H1_N]i32; mb1: [H1_N]i8; b2: [H2_N]i32; mb2: [H2_N]i8; b3: [C_N]i32; mb3: [C_N]i8
	B1: [H1_N * C_N]i8; B2: [H2_N * C_N]i8
	for i in 0 ..< H1_N * D_IN  { m := crd.crd_rng_range_i32(&r, -th, th); M1[i] = i8(m); W1[i] = 1 if m >= th else (-1 if m <= -th else 0) }
	for i in 0 ..< H2_N * H1_N  { m := crd.crd_rng_range_i32(&r, -th, th); M2[i] = i8(m); W2[i] = 1 if m >= th else (-1 if m <= -th else 0) }
	for i in 0 ..< H1_N { B1[i * C_N + (i % C_N)] = 1; B1[i * C_N + ((i + 1 + (i / C_N) % (C_N - 1)) % C_N)] = -1 }
	for i in 0 ..< H2_N { B2[i * C_N + (i % C_N)] = 1; B2[i * C_N + ((i + 1 + (i / C_N) % (C_N - 1)) % C_N)] = -1 }
	h1: [H1_N]i32; h2: [H2_N]i32; z: [C_N]i32
	ord: [256]int; for i in 0 ..< len(tr) { ord[i] = i }
	for _ in 0 ..< 45 {
		for i := len(tr) - 1; i > 0; i -= 1 { j := int(crd.crd_rng_u64(&r) % u64(i + 1)); ord[i], ord[j] = ord[j], ord[i] }
		for ii in 0 ..< len(tr) {
			s := tr[ord[ii]]
			_ = pc_deep3_sample_step(s.x, s.y, W1[:], M1[:], W2[:], M2[:], W3[:], M3[:], b1[:], b2[:], b3[:], mb1[:], mb2[:], mb3[:], B1[:], B2[:], h1[:], h2[:], z[:])
		}
	}
	ok := 0
	for s in te {
		pc_fwd3(s.x, W1[:], W2[:], W3[:], b1[:], b2[:], b3[:], h1[:], h2[:], z[:])
		p := 0; for k in 1 ..< C_N { if z[k] > z[p] { p = k } }
		if p == s.y { ok += 1 }
	}
	return ok
}

run_iff_hn :: proc(tr, te: []DX, hard_neg: bool, seed: u64) -> (joint_ok, dir_ok: int) {
	D_FF :: 16; H :: 64; r := crd.crd_rng_seed(seed)
	th: i32 = 20; tl: i32 = 10; mc: i32 = 64
	W1: [H*D_FF]i8; M1: [H*D_FF]i8; W2: [H*H]i8; M2: [H*H]i8
	b1: [H]i32; mb1: [H]i8; b2: [H]i32; mb2: [H]i8
	for i in 0 ..< H*D_FF { m := crd.crd_rng_range_i32(&r, -th, th); M1[i] = i8(m); W1[i] = 1 if m >= th else (-1 if m <= -th else 0) }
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

run_lc5 :: proc(r_seed: u64) -> (pre_ok, self_new, self_cls, wit_new, wit_cls: int) {
	H :: 48; th: i32 = 24; tl: i32 = 12; mc: i32 = 64
	r := crd.crd_rng_seed(r_seed)
	tr0 := mk_dx(&r, 256, 0); defer delete(tr0)
	te0 := mk_dx(&r, 256, 0); defer delete(te0)
	tr1 := mk_dx(&r, 256, 1); defer delete(tr1)
	te1 := mk_dx(&r, 256, 1); defer delete(te1)
	W1: [H*D_IN]i8; M1: [H*D_IN]i8; W2: [C_N*H]i8; M2: [C_N*H]i8; b1: [H]i32; mb1: [H]i8; b2: [C_N]i32; mb2: [C_N]i8
	B: [H*C_N]i8; st1: [H*D_IN]u8; st2: [C_N*H]u8; sb1: [H]u8; sb2: [C_N]u8; ust: [H]u8
	for i in 0 ..< H*D_IN { m := crd.crd_rng_range_i32(&r, -th, th); M1[i] = i8(m); W1[i] = 1 if m >= th else (-1 if m <= -th else 0) }
	for i in 0 ..< H { B[i*C_N + (i % C_N)] = 1; B[i*C_N + ((i + 1 + (i/C_N)%(C_N-1)) % C_N)] = -1 }
	hb: [H]i32; zb: [C_N]i32; clk: u32 = 0; calm: u32 = 0
	for _ in 0 ..< 35 {
		for s in tr0 { sx := s.x; _, _ = crd.crd_idfa_step_v2(sx[:], s.y, W1[:], M1[:], b1[:], mb1[:], W2[:], M2[:], b2[:], mb2[:], B[:], st1[:], st2[:], sb1[:], sb2[:], ust[:], 12, th, tl, mc, &clk, &calm, false, 16, 12, 26, hb[:], zb[:]) }
	}
	for s in te0 { sx := s.x; crd.crd_mlp2_forward(sx[:], W1[:], b1[:], W2[:], b2[:], hb[:], zb[:]); p := 0; for k in 1 ..< C_N { if zb[k] > zb[p] { p = k } }; if p == s.y { pre_ok += 1 } }
	W1s := W1; M1s := M1; b1s := b1; mb1s := mb1; W2s := W2; M2s := M2; b2s := b2; mb2s := mb2
	W1w := W1; M1w := M1; b1w := b1; mb1w := mb1; W2w := W2; M2w := M2; b2w := b2; mb2w := mb2
	for _ in 0 ..< 30 {
		for s in tr1 {
			sx := s.x
			crd.crd_mlp2_forward(sx[:], W1s[:], b1s[:], W2s[:], b2s[:], hb[:], zb[:])
			yp := 0; for k in 1 ..< C_N { if zb[k] > zb[yp] { yp = k } }
			_, _ = crd.crd_idfa_step_v2(sx[:], yp, W1s[:], M1s[:], b1s[:], mb1s[:], W2s[:], M2s[:], b2s[:], mb2s[:], B[:], st1[:], st2[:], sb1[:], sb2[:], ust[:], 12, th, tl, mc, &clk, &calm, false, 16, 12, 26, hb[:], zb[:])
			_, _ = crd.crd_idfa_step_v2(sx[:], s.y, W1w[:], M1w[:], b1w[:], mb1w[:], W2w[:], M2w[:], b2w[:], mb2w[:], B[:], st1[:], st2[:], sb1[:], sb2[:], ust[:], 12, th, tl, mc, &clk, &calm, false, 16, 12, 26, hb[:], zb[:])
		}
	}
	sc_seen: [4]bool; wc_seen: [4]bool
	for s in te1 {
		sx := s.x
		crd.crd_mlp2_forward(sx[:], W1s[:], b1s[:], W2s[:], b2s[:], hb[:], zb[:]); ps := 0; for k in 1 ..< C_N { if zb[k] > zb[ps] { ps = k } }; sc_seen[ps] = true; if ps == s.y { self_new += 1 }
		crd.crd_mlp2_forward(sx[:], W1w[:], b1w[:], W2w[:], b2w[:], hb[:], zb[:]); pw := 0; for k in 1 ..< C_N { if zb[k] > zb[pw] { pw = k } }; wc_seen[pw] = true; if pw == s.y { wit_new += 1 }
	}
	for k in 0 ..< 4 { if sc_seen[k] { self_cls += 1 }; if wc_seen[k] { wit_cls += 1 } }
	return
}

main :: proc() {
	args := os.args
	if len(args) >= 4 && (args[1] == "--cold-write" || args[1] == "--cold-verify" || args[1] == "--cold-tamper") {
		hz, _ := strconv.parse_uint(args[3], 10)
		m := crd.crd_make_mother()
		r := crd.Crd_Receipt_64{magic_ver = crd.CRD_MAGIC, belnap = crd.CRD_BELNAP_TRUE}
		st := crd.Crd_State_64{flags = m.flags, last_mode = 2}
		snap := [8]u64{251, 0, 251, 247, 163, 4, 23832, 0}
		if args[1] == "--cold-write" {
			res := crd.crd_cold_write(args[2], &m, &r, &st, &snap, u32(hz))
			if !res.ok { os.exit(2) }
			fmt.printf("COLD_WRITE_OK H=%d abi=0x%08x inc_w=%d digest=%s\n", res.horizon, res.envelope_abi, res.incarnation_written, string(res.digest_hex[:16]))
			os.exit(0)
		}
		if args[1] == "--cold-tamper" {
			snap[0] ~= 0xDEAD_BEEF
			res := crd.crd_cold_verify(args[2], &m, &r, &st, &snap, u32(hz))
			if res.snap_ok { os.exit(3) }
			fmt.printf("COLD_TAMPER_CAUGHT H=%d snap_ok=%v\n", res.horizon, res.snap_ok)
			os.exit(0)
		}
		res := crd.crd_cold_verify(args[2], &m, &r, &st, &snap, u32(hz))
		if !res.ok { os.exit(4) }
		fmt.printf("COLD_VERIFY_OK H=%d inc_r=%d reopen_bytes=%d sha_checks=%d handles=%d digest=%s\n",
			res.horizon, res.incarnation_reopened, res.reopen_payload_bytes, res.reopen_payload_sha_checks, res.max_live_handles, string(res.digest_hex[:16]))
		os.exit(0)
	}

	fx_path := args[1] if len(args) >= 2 else "hc1_fixture.bin"
	out_dir := args[2] if len(args) >= 3 else "."
	_ = os.make_directory_all(out_dir)

	fx, rd_err := os.read_entire_file(fx_path, context.allocator)
	if rd_err != nil { fmt.eprintln("FIXTURE READ FAILED"); os.exit(9) }
	defer delete(fx)
	off := 0
	tr_fx: [256]DX; te_fx: [256]DX
	for i in 0 ..< 256 { for j in 0 ..< 12 { tr_fx[i].x[j] = i32(i8(fx[off])); off += 1 } }
	for i in 0 ..< 256 { tr_fx[i].y = int(i8(fx[off])); off += 1 }
	for i in 0 ..< 256 { for j in 0 ..< 12 { te_fx[i].x[j] = i32(i8(fx[off])); off += 1 } }
	for i in 0 ..< 256 { te_fx[i].y = int(i8(fx[off])); off += 1 }

	W1: [H1_N * D_IN]i8; M1: [H1_N * D_IN]i8
	W2: [H2_N * H1_N]i8; M2: [H2_N * H1_N]i8
	W3: [C_N * H2_N]i8;  M3: [C_N * H2_N]i8
	b1: [H1_N]i32; mb1: [H1_N]i8; b2: [H2_N]i32; mb2: [H2_N]i8; b3: [C_N]i32; mb3: [C_N]i8
	B1: [H1_N * C_N]i8; B2: [H2_N * C_N]i8
	for i in 0 ..< H1_N * D_IN { m := i8(fx[off]); off += 1; M1[i] = m; W1[i] = 1 if m >= 24 else (-1 if m <= -24 else 0) }
	for i in 0 ..< H2_N * H1_N { m := i8(fx[off]); off += 1; M2[i] = m; W2[i] = 1 if m >= 24 else (-1 if m <= -24 else 0) }
	for i in 0 ..< H1_N { B1[i * C_N + (i % C_N)] = 1; B1[i * C_N + ((i + 1 + (i / C_N) % (C_N - 1)) % C_N)] = -1 }
	for i in 0 ..< H2_N { B2[i * C_N + (i % C_N)] = 1; B2[i * C_N + ((i + 1 + (i / C_N) % (C_N - 1)) % C_N)] = -1 }

	orders_off := off
	off += 45 * 256 * 2
	exp_M3 := fx[off : off + 128]; off += 128
	exp_W3 := fx[off : off + 128]; off += 128
	exp_M2 := fx[off : off + 1536]; off += 1536
	exp_W2 := fx[off : off + 1536]; off += 1536
	exp_M1 := fx[off : off + 576]; off += 576
	exp_W1 := fx[off : off + 576]; off += 576
	exp_b1_off := off; off += 192
	exp_b2_off := off; off += 128
	exp_b3_off := off; off += 16
	exp_preds := fx[off : off + 256]; off += 256
	dig_off := off

	// Run lockstep across ALL 45 epochs on Python's exact fixture!
	h1: [H1_N]i32; h2: [H2_N]i32; z: [C_N]i32
	first_div_ep := -1; ep_mm := 0
	for ep in 0 ..< 45 {
		kr := 0
		for si in 0 ..< 256 {
			idx := int(get_u16(fx, orders_off + (ep * 256 + si) * 2))
			s := tr_fx[idx]
			kr = pc_deep3_sample_step(s.x, s.y, W1[:], M1[:], W2[:], M2[:], W3[:], M3[:], b1[:], b2[:], b3[:], mb1[:], mb2[:], mb3[:], B1[:], B2[:], h1[:], h2[:], z[:])
		}
		got := [13]u64{
			pc_hash_i32(h1[:]), pc_hash_i32(h2[:]), pc_hash_i32(z[:]), u64(kr),
			pc_hash_i8(M3[:]), pc_hash_i8(W3[:]),
			pc_hash_i8(M2[:]), pc_hash_i8(W2[:]),
			pc_hash_i8(M1[:]), pc_hash_i8(W1[:]),
			pc_hash_i32(b1[:]), pc_hash_i32(b2[:]), pc_hash_i32(b3[:]),
		}
		for ti in 0 ..< 13 {
			want := get_u64(fx, dig_off + (ep * 13 + ti) * 8)
			if got[ti] != want {
				ep_mm += 1
				if first_div_ep == -1 { first_div_ep = ep }
			}
		}
	}
	w_mm := 0
	for i in 0 ..< 128  { if M3[i] != i8(exp_M3[i]) || W3[i] != i8(exp_W3[i]) { w_mm += 1 } }
	for i in 0 ..< 1536 { if M2[i] != i8(exp_M2[i]) || W2[i] != i8(exp_W2[i]) { w_mm += 1 } }
	for i in 0 ..< 576  { if M1[i] != i8(exp_M1[i]) || W1[i] != i8(exp_W1[i]) { w_mm += 1 } }
	for i in 0 ..< 48   { if b1[i] != get_i32(fx, exp_b1_off + i * 4) { w_mm += 1 } }
	for i in 0 ..< 32   { if b2[i] != get_i32(fx, exp_b2_off + i * 4) { w_mm += 1 } }
	for i in 0 ..< 4    { if b3[i] != get_i32(fx, exp_b3_off + i * 4) { w_mm += 1 } }
	fx_ok := 0; pred_mm := 0
	for i in 0 ..< 256 {
		s := te_fx[i]
		pc_fwd3(s.x, W1[:], W2[:], W3[:], b1[:], b2[:], b3[:], h1[:], h2[:], z[:])
		p := 0; for k in 1 ..< C_N { if z[k] > z[p] { p = k } }
		if u8(p) != exp_preds[i] { pred_mm += 1 }
		if p == s.y { fx_ok += 1 }
	}

	// CP-G3: 16 fresh independent native Odin seeds (SplitMix64, NOT Python!)
	t0 := time.tick_now()
	rng_d := crd.crd_rng_seed(20261222)
	tr_n := mk_dx(&rng_d, 256, 0); defer delete(tr_n)
	te_n := mk_dx(&rng_d, 256, 0); defer delete(te_n)
	seeds16: [16]int
	s_min := 256; s_max := 0; s_sum := 0
	for si in 0 ..< 16 {
		acc := run_deep3_native(tr_n, te_n, u64(1001 + si * 7919))
		seeds16[si] = acc
		if acc < s_min { s_min = acc }
		if acc > s_max { s_max = acc }
		s_sum += acc
	}
	// Also record exact original v2 seed=42 on Odin data for bisect record!
	orig_v2_42 := run_deep3_native(tr_n, te_n, 42)
	s16_ns := time.duration_nanoseconds(time.tick_since(t0))

	// CP-G4: Non-regression on omega01, omega03, omega04
	iff_rj, iff_rd := run_iff_hn(tr_n, te_n, false, 7)
	iff_hj, iff_hd := run_iff_hn(tr_n, te_n, true, 7)
	lc5_pre, lc5_sn, lc5_sc, lc5_wn, lc5_wc := run_lc5(42)

	rpc := crd.crd_rng_seed(99)
	D2 :: 8; D1 :: 16; D0 :: 48
	W2t: [D1*D2]i8; W1t: [D0*D1]i8; W2p: [D1*D2]i8; M2p: [D1*D2]i8; W1p: [D0*D1]i8; M1p: [D0*D1]i8
	for i in 0 ..< D1*D2 { W2t[i] = i8(crd.crd_rng_range_i32(&rpc, -1, 1)); m := crd.crd_rng_range_i32(&rpc, -24, 24); M2p[i] = i8(m); W2p[i] = 1 if m >= 24 else (-1 if m <= -24 else 0) }
	for i in 0 ..< D0*D1 { W1t[i] = i8(crd.crd_rng_range_i32(&rpc, -1, 1)); m := crd.crd_rng_range_i32(&rpc, -24, 24); M1p[i] = i8(m); W1p[i] = 1 if m >= 24 else (-1 if m <= -24 else 0) }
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
			ie, _, mv := crd.crd_ipc_gauss_seidel_step(z2p[pi][:], x0p[pi][:], W2p[:], M2p[:], W1p[:], M1p[:], 6, false, 4, 24, 12, 64, p1b[:], p1a[:], x1b[:], e0b[:])
			ee += ie; ip_mv += mv
		}
		if ep == 0 { ip_s = ee }
		if ep == 59 { ip_e = ee }
	}

	sb := strings.builder_make(); defer strings.builder_destroy(&sb)
	fmt.sbprintf(&sb, "{{\n")
	fmt.sbprintf(&sb, "  \"schema\": \"credit-idfa-parity-a002-receipt-v1\",\n")
	fmt.sbprintf(&sb, "  \"campaign\": \"credit-idfa-parity-a002\",\n")
	fmt.sbprintf(&sb, "  \"authority\": \"proposed\",\n")
	fmt.sbprintf(&sb, "  \"scientific_qualification\": \"HOLD\",\n")
	fmt.sbprintf(&sb, "  \"review_kind\": \"ai_only_self_audit\",\n")
	fmt.sbprintf(&sb, "  \"zero_float\": true,\n  \"core_divmod\": 0,\n  \"ocellus_slots_used\": 0,\n")
	fmt.sbprintf(&sb, "  \"fixture_parity_cpg2\": {{\"fx_ok_256\": %d, \"ep_digest_mm\": %d, \"weight_mm\": %d, \"pred_mm\": %d, \"first_div_ep\": %d, \"final_w3_sha\": \"%016x\", \"final_w2_sha\": \"%016x\", \"final_w1_sha\": \"%016x\"}},\n",
		fx_ok, ep_mm, w_mm, pred_mm, first_div_ep, pc_hash_i8(W3[:]), pc_hash_i8(W2[:]), pc_hash_i8(W1[:]))
	fmt.sbprintf(&sb, "  \"native_v2_seed42_repro\": %d,\n", orig_v2_42)
	fmt.sbprintf(&sb, "  \"native_16seed_cpg3\": {{\"min\": %d, \"max\": %d, \"sum\": %d, \"mean_x100\": %d, \"vals\": [%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d]}},\n",
		s_min, s_max, s_sum, (s_sum * 100) / 16,
		seeds16[0], seeds16[1], seeds16[2], seeds16[3], seeds16[4], seeds16[5], seeds16[6], seeds16[7],
		seeds16[8], seeds16[9], seeds16[10], seeds16[11], seeds16[12], seeds16[13], seeds16[14], seeds16[15])
	fmt.sbprintf(&sb, "  \"non_regression_cpg4\": {{\"omega01_iff\": [%d,%d,%d,%d], \"omega03_lc5\": [%d,%d,%d,%d,%d], \"omega04_ipc48\": [%d,%d,%d]}}\n",
		iff_rj, iff_rd, iff_hj, iff_hd, lc5_pre, lc5_sn, lc5_sc, lc5_wn, lc5_wc, ip_s, ip_e, ip_mv)
	fmt.sbprintf(&sb, "}}\n")
	_ = os.write_entire_file(fmt.tprintf("%s\\CRD-A002-PARITY-RECEIPT.json", out_dir), transmute([]u8)strings.to_string(sb))
	bsb := strings.builder_make(); defer strings.builder_destroy(&bsb)
	fmt.sbprintf(&bsb, "suite,elapsed_ns\nnative_16seed_deep3,%d\n", s16_ns)
	_ = os.write_entire_file(fmt.tprintf("%s\\CRD-A002-BENCH.csv", out_dir), transmute([]u8)strings.to_string(bsb))

	fmt.printf("CRD_A002_DONE fx=%d/256 ep_mm=%d w_mm=%d pred_mm=%d v2_s42=%d s16_min_mean_max=%d/%d.%02d/%d iff=%d/%d->%d/%d lc5=%d(%d/4)_%d(%d/4) ipc=%d->%d(mv=%d)\n",
		fx_ok, ep_mm, w_mm, pred_mm, orig_v2_42, s_min, s_sum / 16, ((s_sum * 100) / 16) % 100, s_max,
		iff_rj, iff_rd, iff_hj, iff_hd, lc5_sn, lc5_sc, lc5_wn, lc5_wc, ip_s, ip_e, ip_mv)
}
