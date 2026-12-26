package pantheon_r6_tests

import "core:mem"
import "core:testing"
import r6 "../src"
import holo "../../../../holo/src"
import pld "../../../../paladin/src"

@(test)
test_r6_abi_and_bch51 :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(r6.R6_Receipt_64), 64)
	testing.expect_value(t, align_of(r6.R6_Receipt_64), 64)
	testing.expect_value(t, size_of(holo.Holo_SDM16), 28992)

	codec: r6.R6_Bch_Codec
	r6.r6_bch_codec_init(&codec)
	rng := r6.R6_Rng{0x1234_5678}
	for _ in 0 ..< 32 {
		msg := r6.r6_rng_next(&rng) & r6.R6_DATA_MASK51
		w := r6.r6_bch64_encode51(&codec, msg)
		testing.expect_value(t, pld.bch64_syndrome(w), u16(0))
		testing.expect_value(t, r6.r6_bch64_extract51(&codec, w), msg)
	}
}

@(test)
test_r6_upsert_delete_and_stealth_heal :: proc(t: ^testing.T) {
	codec: r6.R6_Bch_Codec
	r6.r6_bch_codec_init(&codec)
	db := new(r6.R6_HoloDB); defer free(db)
	r6.r6_db_init(db, .ISO_D_BITLANE_HEAL)

	// Fill bank 0 to 100% (16 slots)
	keys: [16]holo.Holo_Vec
	vals: [16]u64
	rng := r6.R6_Rng{0x7777_1111}
	found := 0
	for found < 16 {
		k: holo.Holo_Vec
		for w in 0 ..< holo.HOLO_WORDS { k[w] = r6.r6_rng_next(&rng) }
		b, _, _ := holo.holo_sdm16_route(&db.router, k)
		if b != 0 { continue }
		keys[found] = k
		vals[found] = r6.r6_rng_next(&rng) & r6.R6_DATA_MASK51
		st, _, _ := r6.r6_upsert(db, &codec, k, vals[found])
		testing.expect_value(t, st, r6.R6_Status.OK_UPSERTED)
		found += 1
	}
	// Inject 2-lane stealth +/-32 tamper into frame 0 of bank 0 (divides evenly by 16 -> left == 0!)
	db.frames[3] += -32 if db.frames[3] >= 0 else 32
	db.frames[19] += -32 if db.frames[19] >= 0 else 32
	for i in 0 ..< 16 {
		g := r6.r6_get(db, &codec, keys[i])
		if g.status == .OK_HEALED_ALL {
			testing.expect_value(t, g.payload51, vals[i])
		} else {
			testing.expect_value(t, g.status, r6.R6_Status.CAUGHT_TAMPER_REFUSED)
		}
	}
	// Delete key 0 -> must report KEY_NOT_FOUND
	_, _, _ = r6.r6_delete(db, keys[0])
	gd := r6.r6_get(db, &codec, keys[0])
	testing.expect(t, (gd.flags & r6.R6_FLAG_KEY_NOT_FOUND) != 0, "deleted key not found")
}

@(test)
test_r6_chain_and_permille :: proc(t: ^testing.T) {
	testing.expect_value(t, r6.r6_permille(256, 256), u32(1000))
	ch := r6.R6_Chain{root = r6.R6_ORIGIN}
	buf: [64 * 4]u8
	for i in 0 ..< 4 {
		rec := r6.R6_Receipt_64{isomer_id = .ISO_D_BITLANE_HEAL, status = .OK_CLEAN, records_live = u16(i * 10)}
		r6.r6_receipt_seal(&ch, &rec)
		mem.copy(&buf[i * 64], &rec, 64)
	}
	ok, root, cnt := r6.r6_verify_chain_bytes(buf[:])
	testing.expect(t, ok && cnt == 4 && root == ch.root, "clean chain ok")
	buf[88] ~= 0x01
	ok2, _, _ := r6.r6_verify_chain_bytes(buf[:])
	testing.expect(t, !ok2, "tampered chain fails")
}

@(test)
test_r6_zero_warm_allocs_10k :: proc(t: ^testing.T) {
	codec: r6.R6_Bch_Codec
	r6.r6_bch_codec_init(&codec)
	db := new(r6.R6_HoloDB); defer free(db)
	r6.r6_db_init(db, .ISO_D_BITLANE_HEAL)

	key: holo.Holo_Vec
	key[0] = 0x1122_3344_5566_7788
	key[2] = 0xCAFE_BABE_DEAD_BEEF
	key[3] = 0x9988_7766_5544_3322
	_, _, _ = r6.r6_upsert(db, &codec, key, 0x12345)

	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	orig := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	defer { context.allocator = orig }

	for it in 0 ..< 10_000 {
		if (it & 3) == 0 {
			_, _, _ = r6.r6_upsert(db, &codec, key, u64(it) & r6.R6_DATA_MASK51)
		} else {
			_ = r6.r6_get(db, &codec, key)
		}
	}
	testing.expect_value(t, len(track.allocation_map), 0)
	testing.expect_value(t, track.total_memory_allocated, i64(0))
	testing.expect_value(t, len(track.bad_free_array), 0)
}
