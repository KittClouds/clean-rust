package liquitsugi_a003

import "core:testing"
import qk1 "../../quantsugi-a001/src"
import qk2 "../../quantsugi-a002/src"
import qk3 "../../quantsugi-a003/src"
import lk1 "../../liquitsugi-a001/src"

@(test)
test_lk3_hysteretic_dissolves_stuck_black_tradeoff :: proc(t: ^testing.T) {
	code := new(qk1.Gf16_Code)
	c := new(Lk3_Hot_Canvas)
	pic := new(qk1.Qk_Fano_Picture)
	defer { free(code); free(c); free(pic) }
	qk1.gf16_code_init(code)
	rng := u64(0x7300_0001)
	for i in 0 ..< lk1.CELLS { z := qk1.qk_rand(&rng); pic[i] = {u8(z), u8(z >> 8), u8(z >> 16)} }

	// 25% stuck-black flicker for 4,000 ticks -> 0 false local melts!
	lk3_hot_init(c); lk3_hot_load_crystal(c, code, pic)
	for tick in 0 ..< 4000 {
		cell := tick & 63
		obs := pic[cell]
		if (qk1.qk_rand(&rng) & 3) == 0 { obs = {0, 0, 0} }
		lk3_observe_cell(c, code, cell, obs)
	}
	testing.expect_value(t, c.metrics.local_melts, u32(0))
	testing.expect_value(t, c.metrics.whole_melts, u32(0))

	// Followed by real 2x2 edit under 20% stuck-black flicker (40 ticks/cell) -> 4/4 welded!
	new_rgb := [3]u8{0xE0, 0x40, 0xA0}
	for round in 0 ..< 40 {
		for k in 0 ..< 4 {
			cell := qk1.cell_index(12 + (k & 1), 12 + (k >> 1))
			obs := new_rgb
			if (qk1.qk_rand(&rng) & 255) < 51 { obs = {0, 0, 0} }
			lk3_observe_cell(c, code, cell, obs)
		}
		_ = round
	}
	testing.expect_value(t, c.metrics.gold_seams_welded, u32(4))
}

@(test)
test_lkj3_sha256_roundtrip_tamper_and_compaction :: proc(t: ^testing.T) {
	code := new(qk1.Gf16_Code)
	c := new(Lk3_Hot_Canvas)
	j := new(Lk3_Cold_Journal)
	j2 := new(Lk3_Cold_Journal)
	pic := new(qk1.Qk_Fano_Picture)
	buf := make([]u8, 65536)
	defer { free(code); free(c); free(j); free(j2); free(pic); delete(buf) }

	qk1.gf16_code_init(code)
	lk3_hot_init(c); lk3_journal_init(j)
	rng := u64(0x7300_0002)
	for i in 0 ..< lk1.CELLS { z := qk1.qk_rand(&rng); pic[i] = {u8(z), u8(z >> 8), u8(z >> 16)} }
	lk3_hot_load_crystal(c, code, pic, j)

	// Push 200 non-snapshot events past the 128-entry cap -> compaction fires cleanly!
	for k in 0 ..< 200 {
		r := lk1.Lk_Receipt_64{tick = u64(k + 2), canvas_digest = lk1.lk_picture_digest(pic)}
		lk1.lk_receipt_seal(&r, j.head_root)
		ok := lk3_journal_append(j, lk1.Lk_Journal_Entry{receipt = r})
		testing.expect(t, ok, "compacting journal must never hit a 128-entry dead wall")
	}
	testing.expect(t, j.compactions > 0, "compaction must have fired")
	testing.expect_value(t, j.total_appends, u32(201))

	n, st := lk3_journal_serialize(j, buf)
	testing.expect_value(t, st, Lk3_Journal_Status.OK)
	testing.expect_value(t, lk3_journal_deserialize(buf[:n], j2), Lk3_Journal_Status.OK)
	testing.expect(t, j2.chain_sha256 == j.chain_sha256, "SHA-256 chain root mismatch")

	// Flip 1 bit in body -> SHA-256 rejects!
	buf[LKJ3_HEADER_BYTES + 10] ~= 1
	testing.expect_value(t, lk3_journal_deserialize(buf[:n], j2), Lk3_Journal_Status.ERR_BAD_SHA256)
}

@(test)
test_lk3_catches_weight5_ram_forgery :: proc(t: ^testing.T) {
	code := new(qk1.Gf16_Code)
	sched := new(qk2.Fano_Chromatic_Schedule)
	inc := new(qk3.Qk3_Cell_Incidence)
	c := new(Lk3_Hot_Canvas)
	pic := new(qk1.Qk_Fano_Picture)
	defer { free(code); free(sched); free(inc); free(c); free(pic) }

	qk1.gf16_code_init(code)
	qk2.qk2_build_fano_chromatic_schedule(sched)
	qk3.qk3_build_incidence(inc)
	rng := u64(0x7300_0003)
	for i in 0 ..< lk1.CELLS { z := qk1.qk_rand(&rng); pic[i] = {u8(z), u8(z >> 8), u8(z >> 16)} }
	lk3_hot_init(c); lk3_hot_load_crystal(c, code, pic)

	// Forge weight-5 legal codeword swap in hot RAM
	delta := qk1.gf16_encode_nibbles(code, 3, 0, 0)
	for m in 0 ..< qk1.MEMBERS {
		if delta[m] != 0 { c.sheet[qk1.fano_cell_of(0, m)].v[m] ~= delta[m] }
	}
	end, _ := lk3_heal_physical_damage(c, code, sched, inc)
	testing.expect_value(t, end, qk3.Qk3_Fano_End.WHOLE_FORGED_REFUSED)
}
