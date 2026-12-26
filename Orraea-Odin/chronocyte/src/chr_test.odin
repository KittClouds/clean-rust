package chronocyte

import "core:testing"

@(test)
test_adders_rca_bk_ks_exact_parity :: proc(t: ^testing.T) {
	rng := chr_rng_seed(0xA008_2026)
	for _ in 0 ..< 100 {
		va: [64]i32; vb: [64]i32
		for i in 0 ..< 64 {
			va[i] = chr_rng_range_i32(&rng, 0, 1023)
			vb[i] = chr_rng_range_i32(&rng, 0, 1023)
		}
		pa: [CHR_K]u64; pb: [CHR_K]u64
		chr_encode_lanes(va, pa[:]); chr_encode_lanes(vb, pb[:])
		or_: [CHR_K]u64; ob: [CHR_K]u64; ok: [CHR_K]u64
		cr := chr_add_rca(pa[:], pb[:], 0, or_[:])
		cb := chr_add_bk(pa[:], pb[:], ob[:])
		ck := chr_add_ks(pa[:], pb[:], ok[:])
		testing.expect_value(t, cr, cb)
		testing.expect_value(t, cr, ck)
		for b in 0 ..< CHR_K {
			testing.expect_value(t, or_[b], ob[b])
			testing.expect_value(t, or_[b], ok[b])
		}
	}
}

@(test)
test_conserved_decay_512ticks_hetero_and_signflip :: proc(t: ^testing.T) {
	rng := chr_rng_seed(1337)
	init_s: [64]i32; init_r: [64]i32
	for i in 0 ..< 64 { init_s[i] = chr_rng_range_i32(&rng, -500, 500); init_r[i] = 512 }
	init_s[0] = 1; init_s[1] = -1; init_s[2] = 400; init_s[3] = -400
	s_bs: [CHR_K]u64; r_bs: [CHR_RES_K]u64
	chr_encode_lanes(init_s, s_bs[:]); chr_encode_lanes(init_r, r_bs[:])
	s_ref := init_s; r_ref := init_r
	for tick in 0 ..< 512 {
		gate: u64 = 0
		for lane in 0 ..< 64 {
			fire := (tick % 2 == 0) if lane < 16 else ((tick % 3 == 0) if lane < 32 else (((tick % 16) < 8) if lane < 48 else true))
			if fire {
				gate |= u64(1) << uint(lane)
				d := r_ref[lane] - s_ref[lane]
				q := d >> 10
				r_ref[lane] = d & 1023
				s_ref[lane] += q
			}
		}
		s_bs, r_bs = chr_decay_conserved_2s(s_bs, r_bs, gate)
		if tick == 200 {
			imp: [64]i32
			for i in 0 ..< 32 { imp[i] = -300 if s_ref[i] >= 0 else 300 }
			ip: [CHR_K]u64; chr_encode_lanes(imp, ip[:])
			s_bs = chr_add_sat_10(s_bs, ip)
			for i in 0 ..< 64 {
				nv := s_ref[i] + imp[i]
				if nv > 511 { nv = 511 }
				if nv < -511 { nv = -511 }
				s_ref[i] = nv
			}
		}
		gs := chr_decode_signed(s_bs[:]); gr := chr_decode_unsigned(r_bs[:])
		for i in 0 ..< 64 {
			testing.expect_value(t, gs[i], s_ref[i])
			testing.expect_value(t, gr[i], r_ref[i])
		}
	}
}

@(test)
test_lift_atomic_roundtrip_and_robdd_64_64 :: proc(t: ^testing.T) {
	rng := chr_rng_seed(0xC005)
	re0: [64]i32; im0: [64]i32
	for i in 0 ..< 48 { re0[i] = chr_rng_range_i32(&rng, -280, 280); im0[i] = chr_rng_range_i32(&rng, -280, 280) }
	hi_r := [16]i32{500,-500,490,-490,511,-511,450,450,-450,-450,480,-480,511,0,0,511}
	hi_i := [16]i32{200,-200,-250,250,-511,511,450,-450,450,-450,300,-300,-100,511,-511,511}
	for i in 0 ..< 16 { re0[48 + i] = hi_r[i]; im0[48 + i] = hi_i[i] }
	re_bs: [CHR_K]u64; im_bs: [CHR_K]u64
	chr_encode_lanes(re0, re_bs[:]); chr_encode_lanes(im0, im_bs[:])
	ovf_hist: [128]u64
	for s in 0 ..< 128 {
		re_bs, im_bs, ovf_hist[s] = chr_rotate_lift_tx(re_bs, im_bs, 2, CHR_MASK64, false, 4)
		testing.expect_value(t, ovf_hist[s] & ((u64(1) << 48) - 1), u64(0))
	}
	for s := 127; s >= 0; s -= 1 {
		cm := ~ovf_hist[s]
		inv_ovf: u64
		re_bs, im_bs, inv_ovf = chr_rotate_lift_tx(re_bs, im_bs, 2, cm, true, 4)
		testing.expect_value(t, inv_ovf, u64(0))
	}
	testing.expect_value(t, chr_decode_signed(re_bs[:]), re0)
	testing.expect_value(t, chr_decode_signed(im_bs[:]), im0)

	// ROTATE_C4 exact 4-step identity
	c_re, c_im := chr_rotate_c4(re_bs, im_bs, CHR_MASK64, true)
	for _ in 0 ..< 3 { c_re, c_im = chr_rotate_c4(c_re, c_im, CHR_MASK64, true) }
	testing.expect_value(t, c_re, re_bs); testing.expect_value(t, c_im, im_bs)

	// ROBDD exhaustive 64/64 verify on 20 random 6-var LUTs
	for _ in 0 ..< 20 {
		lut := chr_rng_u64(&rng)
		pr := chr_robdd_compile_hillclimb(lut)
		out := chr_eval_pins6(&pr, CHR_VAR_MASK)
		testing.expect_value(t, out, lut)
	}
}
