package bolmo_zf

import "core:testing"

@(test)
test_blm_transcendentals_and_nodiv_mod :: proc(t: ^testing.T) {
	// P1 pow2_neg_q16 strictly fits u16, monotone, exact boundary clamp
	testing.expect_value(t, blm_pow2_neg_q16(0), u64(65536))
	testing.expect_value(t, blm_pow2_neg_q16(17 << 12), u64(0))
	prev := blm_pow2_neg_q16(0)
	for d in i64(1) ..= i64(16 << 12) {
		cur := blm_pow2_neg_q16(d)
		testing.expect(t, cur <= prev, "pow2 non-monotone")
		prev = cur
	}
	// log2_pos_q12 exact powers of 2 and carry edge (2^k - 1)
	testing.expect_value(t, blm_log2_pos_q12(1), i64(0))
	testing.expect_value(t, blm_log2_pos_q12(65536), i64(16 << 12))
	testing.expect_value(t, blm_log2_pos_q12(65535), i64(16 << 12)) // carry edge safely rounds without OOB!
	// rcp_u64_q16 handles >u32 values (e.g. 1<<40 cap)
	y, sh := blm_rcp_u64_q16(u64(1) << 40)
	testing.expect(t, y > 0 && sh == 56, "rcp u64 failed on 1<<40")
	// u64_mod_nodiv_2p64 exact vs (2^64) mod b on key edge bounds
	testing.expect_value(t, blm_u64_mod_nodiv_2p64(1), u64(0))
	testing.expect_value(t, blm_u64_mod_nodiv_2p64(2), u64(0))
	testing.expect_value(t, blm_u64_mod_nodiv_2p64(3), u64(1))
	testing.expect_value(t, blm_u64_mod_nodiv_2p64(10), u64(6))
	testing.expect_value(t, blm_u64_mod_nodiv_2p64(u64(1) << 32), u64(0))
	testing.expect_value(t, blm_u64_mod_nodiv_2p64((u64(1) << 32) + 1), u64(1))
	testing.expect_value(t, blm_u64_mod_nodiv_2p64(u64(1) << 63), u64(0))
	testing.expect_value(t, blm_u64_mod_nodiv_2p64(~u64(0)), u64(1))
}

@(test)
test_blm_utf8_and_sampler_beta0 :: proc(t: ^testing.T) {
	masks := blm_build_utf8_masks()
	// Verify adversarial RFC-3629 sequences are all rejected!
	check_bad :: proc(masks: ^[8][4]u64, seq: []u8) -> bool {
		st: u8 = 0
		for b in seq {
			if ((masks[st][b >> 6] >> uint(b & 63)) & 1) == 0 { return true }
			st = blm_utf8_next_state(st, b)
		}
		return st != 0
	}
	testing.expect(t, check_bad(&masks, []u8{0xC0, 0xAF}), "overlong C0 AF")
	testing.expect(t, check_bad(&masks, []u8{0xC1, 0x80}), "overlong C1 80")
	testing.expect(t, check_bad(&masks, []u8{0xE0, 0x80, 0xAF}), "overlong E0 80 AF")
	testing.expect(t, check_bad(&masks, []u8{0xED, 0xA0, 0x80}), "surrogate ED A0 80")
	testing.expect(t, check_bad(&masks, []u8{0xF0, 0x80, 0x80, 0xAF}), "overlong F0")
	testing.expect(t, check_bad(&masks, []u8{0xF4, 0x90, 0x80, 0x80}), ">U+10FFFF F4 90")
	testing.expect(t, check_bad(&masks, []u8{0xF5, 0x80, 0x80, 0x80}), "invalid F5")
	// Valid multi-byte UTF-8: café, 東京, 🦊
	testing.expect(t, !check_bad(&masks, []u8{'c','a','f',0xC3,0xA9,0xE6,0x9D,0xB1,0xE4,0xBA,0xAC,0xF0,0x9F,0xA6,0x8A}), "valid UTF-8")

	// Split-mass + beta_q8=0 greedy fix
	logits: [512]i64
	for i in 0 ..< 512 { logits[i] = -(20 << 12) }
	// log2(0.30)*4096 = -7115, log2(0.05)*4096 = -17703, log2(0.35)*4096 = -6204
	logits['s'] = -7115; logits['s' + 256] = -7115
	logits['t'] = -17703; logits['t' + 256] = -6204
	allow := [4]u64{~u64(0), ~u64(0), ~u64(0), ~u64(0)}
	bg, _, _ := blm_sample_fused_512_bucket256(&logits, &allow, 0, 0, 256, 1)
	testing.expect_value(t, bg, u8('s'))
	bz, cz, _ := blm_sample_fused_512_bucket256(&logits, &allow, 65536, 0, 0, 1)
	testing.expect_value(t, bz, u8('t'))
	testing.expect_value(t, cz, u8(1))
}

@(test)
test_blm_boundary_stream_and_task_arith :: proc(t: ^testing.T) {
	ks: [30][2]i32; qs: [30][2]i32
	for i in 0 ..< 30 { ks[i] = {100, 0}; qs[i] = {100, 0} }
	qs[10] = {-100, 0}; qs[22] = {-100, 0}
	full: [30]bool; fn := 0
	bs_f: Blm_Boundary_Stream
	for i in 0 ..< 30 {
		if em, fr := blm_boundary_stream_step(&bs_f, qs[i][:], ks[i][:], 0, 8); em { full[fn] = fr; fn += 1 }
	}
	if em, fr := blm_boundary_stream_flush(&bs_f, 8); em { full[fn] = fr; fn += 1 }
	testing.expect_value(t, fn, 30)

	chunked: [30]bool; cn := 0
	bs_c: Blm_Boundary_Stream
	for i in 0 ..< 10 {
		if em, fr := blm_boundary_stream_step(&bs_c, qs[i][:], ks[i][:], 0, 8); em { chunked[cn] = fr; cn += 1 }
	}
	for i in 10 ..< 20 {
		if em, fr := blm_boundary_stream_step(&bs_c, qs[i][:], ks[i][:], 0, 8); em { chunked[cn] = fr; cn += 1 }
	}
	for i in 20 ..< 30 {
		if em, fr := blm_boundary_stream_step(&bs_c, qs[i][:], ks[i][:], 0, 8); em { chunked[cn] = fr; cn += 1 }
	}
	if em, fr := blm_boundary_stream_flush(&bs_c, 8); em { chunked[cn] = fr; cn += 1 }
	testing.expect_value(t, cn, 30)
	for i in 0 ..< 30 { testing.expect_value(t, chunked[i], full[i]) }

	// Guarded Task Arithmetic u128 check + n=4 stitching proof
	w_bo := [2]i32{11, -19}; w_pt := [2]i32{10, -20}; w_it := [2]i32{14, -18}; out: [2]i32
	testing.expect(t, blm_task_arithmetic_merge_guarded(w_bo[:], w_pt[:], w_it[:], 990, 1_000_000, 230, out[:]), "cos 0.99 admitted")
	testing.expect_value(t, out[0], i32(15)); testing.expect_value(t, out[1], i32(-17))
	testing.expect(t, !blm_task_arithmetic_merge_guarded(w_bo[:], w_pt[:], w_it[:], 600, 1_000_000, 230, out[:]), "cos 0.60 refused")
	testing.expect_value(t, out[0], i32(11)); testing.expect_value(t, out[1], i32(-19))
	n0a, n0b, n4a, n4b := blm_stitch_n4_proof()
	testing.expect_value(t, n0a, u64(256)); testing.expect_value(t, n0b, u64(256))
	testing.expect_value(t, n4a, u64(0));   testing.expect_value(t, n4b, u64(16_777_216))
}
