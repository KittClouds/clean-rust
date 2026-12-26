package pantheon_r5_tests

import "core:mem"
import "core:testing"
import r5 "../src"
import ntt "../../../../ntt/src"
import sym "../../../../symphonia/src"

@(test)
test_r5_abi_and_permille :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(r5.R5_Receipt_64), 64)
	testing.expect_value(t, align_of(r5.R5_Receipt_64), 64)
	testing.expect_value(t, r5.r5_permille(0, 100), u32(0))
	testing.expect_value(t, r5.r5_permille(100, 100), u32(1000))
	testing.expect_value(t, r5.r5_f1_permille(10, 0, 0), u32(1000))
	testing.expect_value(t, r5.r5_f1_permille(0, 5, 5), u32(0))
}

@(test)
test_r5_discover_and_p380_refusal :: proc(t: ^testing.T) {
	ctx, ok := ntt.ctx_make(12)
	testing.expect(t, ok, "ntt ctx_make(12)")
	defer ntt.ctx_destroy(&ctx)
	scr := new(r5.R5_Discover_Scratch)
	defer free(scr)
	buf: [r5.R5_W]i64

	// Clean p = 137, off = 29
	for i in 0 ..< r5.R5_W { buf[i] = 1 if (i % 137) == 29 else 0 }
	res := r5.r5_ntt_discover_2048(&ctx, scr, buf[:])
	testing.expect(t, res.found && res.period == 137 && res.offset == 29, "recover p=137 off=29")

	// Out-of-range negative control p = 380 (must refuse, NOT alias to 190!)
	for i in 0 ..< r5.R5_W { buf[i] = 1 if (i % 380) == 17 else 0 }
	res380 := r5.r5_ntt_discover_2048(&ctx, scr, buf[:])
	testing.expect(t, !res380.found, "refuse p=380 without 190 alias")
}

@(test)
test_r5_crt_and_chain :: proc(t: ^testing.T) {
	prog, cp, co, st := r5.r5_compile_crt(13, 5, 97, 41)
	testing.expect(t, st == .OK_LOCKED && cp == 13 * 97, "coprime CRT ok")
	for tick in u64(0) ..< 4096 {
		got := sym.tl_tick(&prog)
		want := (tick % 13 == 5) && (tick % 97 == 41)
		if got != want { testing.fail(t); break }
	}
	_ = co

	// Incompatible non-coprime pair: gcd(12, 78) = 6, offsets 1 vs 3
	_, _, _, st2 := r5.r5_compile_crt(12, 1, 78, 3)
	testing.expect_value(t, st2, r5.R5_Status.REFUSED_INCOMPATIBLE)

	// Receipt chain integrity
	ch := r5.R5_Chain{root = r5.R5_ORIGIN}
	buf: [64 * 4]u8
	for i in 0 ..< 4 {
		rec := r5.R5_Receipt_64{isomer_id = .ISO_D_EVENT_GATED, status = .OK_LOCKED, long_period = u16(100 + i)}
		r5.r5_receipt_seal(&ch, &rec)
		mem.copy(&buf[i * 64], &rec, 64)
	}
	cok, root, cnt := r5.r5_verify_chain_bytes(buf[:])
	testing.expect(t, cok && cnt == 4 && root == ch.root, "clean chain ok")
	buf[88] ~= 0x01
	cok2, _, _ := r5.r5_verify_chain_bytes(buf[:])
	testing.expect(t, !cok2, "tampered chain fails")
}

@(test)
test_r5_zero_warm_allocs_10k :: proc(t: ^testing.T) {
	ctx, ok := ntt.ctx_make(12)
	testing.expect(t, ok, "ntt ctx_make(12)")
	defer ntt.ctx_destroy(&ctx)
	st := new(r5.R5_Stream_State)
	defer free(st)
	r5.r5_stream_init(st, .ISO_D_EVENT_GATED)

	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	orig := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	defer { context.allocator = orig }

	for tick in 0 ..< 10_000 {
		pulse := (tick % 17 == 3) || (tick % 113 == 19)
		_, _ = r5.r5_stream_step(st, &ctx, pulse)
	}
	testing.expect_value(t, len(track.allocation_map), 0)
	testing.expect_value(t, track.total_memory_allocated, i64(0))
	testing.expect_value(t, len(track.bad_free_array), 0)
}
