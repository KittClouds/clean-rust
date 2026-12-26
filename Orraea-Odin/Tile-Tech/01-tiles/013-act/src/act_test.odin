package act

import "core:mem"
import "core:testing"

@(test)
test_g00_g04_abi_zero_and_i16_min :: proc(t: ^testing.T) {
	testing.expect(t, size_of(Act_Interval_16) == 16 && align_of(Act_Interval_16) == 16, "Interval16")
	testing.expect(t, size_of(Act_Receipt_64) == 64 && align_of(Act_Receipt_64) == 64, "Receipt64")
	testing.expect(t, size_of(Act_Mother_64) == 64 && align_of(Act_Mother_64) == 64, "Mother64")
	testing.expect(t, size_of(Act_PWL_Table_32) == 32, "PWL ROM 32B")
	testing.expect(t, size_of(Act_Flex_Packed_48) == 48, "FlexPWL packed 48B")
	testing.expect(t, act_abs_i16_safe(-32768) == 32768, "i16_min safe magnitude")
	ts := act_make_pwl_from_knots(ACT_SILU_KNOTS_PASS2)
	tg := act_make_pwl_from_knots(ACT_GELU_KNOTS_PASS2)
	testing.expect(t, act_pwl_q8(0, &ts, ACT_SILU_BS, ACT_SILU_QS) == 0, "SiLU zero")
	testing.expect(t, act_pwl_q8(0, &tg, ACT_GELU_BS, ACT_GELU_QS) == 0, "GELU zero")
	testing.expect(t, act_pwl_q8(-32768, &ts, ACT_SILU_BS, ACT_SILU_QS) == 0, "SiLU i16_min tail")
	testing.expect(t, act_pwl_q8(-32768, &tg, ACT_GELU_BS, ACT_GELU_QS) == 0, "GELU i16_min tail")
	testing.expect(t, act_pwl_q8(32767, &ts, ACT_SILU_BS, ACT_SILU_QS) == 32767, "SiLU i16_max")
}

@(test)
test_g02_g06_g07_scalar_flex_and_gated :: proc(t: ^testing.T) {
	ts := act_make_pwl_from_knots(ACT_SILU_KNOTS_PASS2)
	tg := act_make_pwl_from_knots(ACT_GELU_KNOTS_PASS2)
	fps, ds := act_build_flex_packed(&ts, ACT_SILU_BS)
	fpg, dg := act_build_flex_packed(&tg, ACT_GELU_BS)
	testing.expect(t, ds <= 16 && dg <= 16, "FlexPWL dict fits 16 entries")
	for i in 0 ..< 65536 {
		x := i16(i - 32768)
		testing.expect(t, act_pwl_q8(x, &ts, ACT_SILU_BS, ACT_SILU_QS) == act_pwl_scalar_ref(x, &ACT_SILU_KNOTS_PASS2, ACT_SILU_BS, ACT_SILU_QS), "SiLU scalar parity")
		testing.expect(t, act_pwl_q8(x, &tg, ACT_GELU_BS, ACT_GELU_QS) == act_pwl_scalar_ref(x, &ACT_GELU_KNOTS_PASS2, ACT_GELU_BS, ACT_GELU_QS), "GELU scalar parity")
		if x == 0 {
			testing.expect(t, act_flexpwl_q8(0, &fps, ACT_SILU_BS, ACT_SILU_QS) == 0, "FlexSiLU zero")
			testing.expect(t, act_flexpwl_q8(0, &fpg, ACT_GELU_BS, ACT_GELU_QS) == 0, "FlexGELU zero")
		}
	}
	// Full-width gated SwiGLU check at extreme signed operands
	p, o, sat := act_gated_q8(1024, 1024, &ts, ACT_SILU_BS, ACT_SILU_QS)
	testing.expect(t, !sat && p == act_pwl_q8(1024, &ts, ACT_SILU_BS, ACT_SILU_QS) * 1024 && i64(o) == act_round_rshift_sym(p, 8), "SwiGLU full-width")
}

@(test)
test_g08_g14_grids_and_wire_reject :: proc(t: ^testing.T) {
	// Exhaustive 8x8 product grid (81/81)
	aw: [1]u64; bw: [1]u64
	for a in 0 ..= 8 {
		act_grid_encode_a(a, 8, aw[:])
		for b in 0 ..= 8 {
			act_grid_encode_b(b, 8, bw[:])
			testing.expect(t, act_grid_mul_popcnt(aw[:], bw[:]) == i64(a * b), "8x8 grid exact")
		}
	}
	// Wire serialization + malformed rejection
	ts := act_make_pwl_from_knots(ACT_SILU_KNOTS_PASS2)
	buf := act_encode_rom_wire(.SILU, u8(ACT_SILU_BS), u8(ACT_SILU_QS), &ts)
	k, bs, qs, dt, err := act_decode_rom_wire(buf[:])
	testing.expect(t, err == .Ok && k == .SILU && bs == u8(ACT_SILU_BS) && qs == u8(ACT_SILU_QS) && dt == ts, "ROM wire roundtrip")
	_, _, _, _, e1 := act_decode_rom_wire(buf[:16])
	testing.expect(t, e1 == .Truncated, "reject truncated")
	bm := buf; bm[0] ~= 1
	_, _, _, _, e2 := act_decode_rom_wire(bm[:])
	testing.expect(t, e2 == .Bad_Magic, "reject bad magic")
	bc := buf; bc[20] ~= 1
	_, _, _, _, e3 := act_decode_rom_wire(bc[:])
	testing.expect(t, e3 == .Bad_CRC, "reject bad crc")
	bz := buf; bz[16] = 1
	nc := act_crc32_bytes(bz[16:48])
	bz[12] = u8(nc); bz[13] = u8(nc >> 8); bz[14] = u8(nc >> 16); bz[15] = u8(nc >> 24)
	_, _, _, _, e4 := act_decode_rom_wire(bz[:])
	testing.expect(t, e4 == .Bad_Zero_Preserve, "reject bad zero preserve")
}

@(test)
test_g10_g13_rmq_zero_alloc_and_composed :: proc(t: ^testing.T) {
	rmq := new(Act_Block_RMQ); defer free(rmq)
	ts := act_make_pwl_from_knots(ACT_SILU_KNOTS_PASS2)
	act_build_rmq(rmq, &ts, ACT_SILU_BS, ACT_SILU_QS)

	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	orig := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	r := act_run_composed_regime(rmq, 2, 12345)
	context.allocator = orig
	testing.expect(t, track.total_allocation_count == 0, "0 warm allocs in composed RMQ path")
	testing.expect(t, r.mismatches == 0 && r.soundness_errs == 0 && r.terms_used < r.terms_full, "composed large_margin exact & saves")
}
