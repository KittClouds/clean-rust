package pantheon_r4_tests

import "core:math/bits"
import "core:mem"
import "core:testing"
import r4 "../src"
import pld "../../../../paladin/src"
import lst "../../../../liquid_transducer-a003/src"

@(test)
test_r4_abi_and_sizes :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(r4.R4_Receipt_64), 64)
	testing.expect_value(t, align_of(r4.R4_Receipt_64), 64)
	testing.expect_value(t, size_of(lst.Lst_Cell_640), 640)
	testing.expect(t, size_of(r4.R4_Bch_Codec) > 0, "R4_Bch_Codec > 0")
}

@(test)
test_r4_bch51_roundtrip_and_wt6 :: proc(t: ^testing.T) {
	codec: r4.R4_Bch_Codec
	r4.r4_bch_codec_init(&codec)
	rng := r4.R4_Rng{0x1234_5678_9ABC_DEF0}
	for _ in 0 ..< 64 {
		msg := r4.r4_rng_next(&rng) & r4.R4_DATA_MASK51
		w := r4.r4_bch64_encode51(&codec, msg)
		testing.expect_value(t, pld.bch64_syndrome(w), u16(0))
		testing.expect_value(t, r4.r4_bch64_extract51(&codec, w), msg)
		// 1-bit flip -> repaired cleanly
		w1 := w ~ (u64(1) << (r4.r4_rng_below(&rng, 64)))
		rw, rc := pld.bch64_repair_blind(&codec.tables, w1)
		testing.expect(t, rw == w && rc.status == .REPAIRED_WITHIN_RADIUS, "1b repair exact")
	}
	// Real wt-6 codeword & wt-4 miscorrection
	cw := r4.r4_find_wt6_codeword(&codec, &rng)
	testing.expect(t, cw != 0 && pld.bch64_syndrome(cw) == 0 && bits.count_ones(cw) == 6, "valid wt-6 codeword")
	e4 := r4.r4_find_wt4_miscorrect(&codec, &rng)
	testing.expect(t, e4 != 0 && bits.count_ones(e4) == 4, "valid wt-4 error")
	_, rc4 := pld.bch64_repair_blind(&codec.tables, e4)
	testing.expect(t, rc4.status == .REPAIRED_WITHIN_RADIUS, "wt-4 must miscorrect in blind BCH")
}

@(test)
test_r4_pad50_and_chain :: proc(t: ^testing.T) {
	codec: r4.R4_Bch_Codec
	r4.r4_bch_codec_init(&codec)
	pkt := r4.r4_pack_pkt13(5, 1, 42)
	blks, ok := r4.r4_encode_packet(&codec, pkt)
	testing.expect(t, ok, "encode ok")
	// Corrupt block 5 with a real wt-6 BCH64 codeword (bypasses BCH64, triggers pad50 check!)
	rng := r4.R4_Rng{0x5555_1234}
	cw := r4.r4_find_wt6_codeword(&codec, &rng)
	blks[5] ~= cw
	dec := r4.r4_decode_packet(&codec, .ISO_C_3TIER_DROP, blks, nil)
	testing.expect(t, !dec.accepted && (dec.flags & r4.R4_FLAG_PAD50_CORRUPT) != 0, "wt-6 in block 5 triggers pad50 rejection")

	// Chain integrity
	ch := r4.R4_Chain{root = r4.R4_ORIGIN}
	buf: [64 * 4]u8
	for i in 0 ..< 4 {
		rec := r4.R4_Receipt_64{
			isomer_id = .ISO_D_3TIER_HEAL,
			status = .OK_CLEAN,
			learned_count = u16(i),
		}
		r4.r4_receipt_seal(&ch, &rec)
		mem.copy(&buf[i * 64], &rec, 64)
	}
	cok, root, cnt := r4.r4_verify_chain_bytes(buf[:])
	testing.expect(t, cok && cnt == 4 && root == ch.root, "clean chain ok")
	buf[99] ~= 0x01
	cok2, _, _ := r4.r4_verify_chain_bytes(buf[:])
	testing.expect(t, !cok2, "tampered chain fails")
}

@(test)
test_r4_zero_warm_allocs_10k :: proc(t: ^testing.T) {
	codec: r4.R4_Bch_Codec
	r4.r4_bch_codec_init(&codec)
	cell: lst.Lst_Cell_640
	lst.lst_cell_init(&cell, .SELECTIVE)
	lst.lst_load_crystal(&cell, 0xA55A, 0xFFFF)
	pkt := r4.r4_pack_pkt13(3, 1, 7)
	blks, ok := r4.r4_encode_packet(&codec, pkt)
	testing.expect(t, ok, "encode ok")

	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	orig := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	defer { context.allocator = orig }

	for _ in 0 ..< 10_000 {
		dec := r4.r4_decode_packet(&codec, .ISO_C_3TIER_DROP, blks, nil)
		_ = r4.r4_deliver_to_lst(&cell, dec)
	}
	testing.expect_value(t, len(track.allocation_map), 0)
	testing.expect_value(t, track.total_memory_allocated, i64(0))
	testing.expect_value(t, len(track.bad_free_array), 0)
}
