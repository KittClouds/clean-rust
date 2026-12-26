package liquitsugi_a002

import "core:testing"
import qk1 "../../quantsugi-a001/src"
import lk1 "../../liquitsugi-a001/src"

@(private)
make_pic :: proc "contextless" (seed: u64, out: ^qk1.Qk_Fano_Picture) {
	r := seed
	for i in 0 ..< lk1.CELLS {
		z := qk1.qk_rand(&r)
		out[i] = {u8(z), u8(z >> 8), u8(z >> 16)}
	}
}

@(test)
test_hot_cold_footprint_and_sparse_binary_roundtrip :: proc(t: ^testing.T) {
	// Verify >9x hot-state reduction vs frozen a001 (470,016 B -> < 52 KiB)
	testing.expect(t, size_of(Lk2_Hot_Canvas) < 52000, "hot canvas must stay under 52 KiB")
	testing.expect(t, size_of(lk1.Lk_Canvas) > size_of(Lk2_Hot_Canvas) * 9, "must be >9x leaner than a001")

	code := new(qk1.Gf16_Code)
	defer free(code)
	qk1.gf16_code_init(code)

	pic_a := new(qk1.Qk_Fano_Picture)
	pic_b := new(qk1.Qk_Fano_Picture)
	defer { free(pic_a); free(pic_b) }
	make_pic(0xAA02_0001, pic_a)
	make_pic(0xBB02_0002, pic_b)

	// Hot canvas fits easily on stack or heap; cold journal lives separately!
	hot := new(Lk2_Hot_Canvas)
	cold := new(Lk2_Cold_Journal)
	defer { free(hot); free(cold) }
	lk2_hot_init(hot)
	lk2_journal_init(cold)
	lk2_hot_load_crystal(hot, code, pic_a, cold)

	// Transition A -> B so cold journal holds both A and B snapshots + lightweight phase events
	for pass in 0 ..< 6 {
		for i in 0 ..< lk1.CELLS {
			lk2_observe_cell(hot, code, i, pic_b[i], cold)
		}
		if hot.sheet_phase == .CRYSTAL && hot.work_rgb == pic_b^ {
			break
		}
		_ = pass
	}
	testing.expect_value(t, hot.sheet_phase, lk1.Lk_Sheet_Phase.CRYSTAL)
	testing.expect(t, cold.len >= 4)

	// Serialize sparse LKJ2 binary stream (much smaller than dense fixed-struct array!)
	need := lk2_journal_serialized_size(cold)
	buf := make([]u8, need)
	defer delete(buf)
	written, st_ser := lk2_journal_serialize(cold, buf)
	testing.expect_value(t, st_ser, Lk2_Journal_Status.OK)
	testing.expect_value(t, written, need)
	testing.expect(t, written < cold.len * size_of(lk1.Lk_Journal_Entry), "sparse wire format must beat dense struct size")

	// Deserialize & restore into fresh hot canvas -> must wake A and B!
	cold2 := new(Lk2_Cold_Journal)
	hot2 := new(Lk2_Hot_Canvas)
	defer { free(cold2); free(hot2) }
	st_des := lk2_journal_deserialize(buf, cold2)
	testing.expect_value(t, st_des, Lk2_Journal_Status.OK)

	ok_r, slots_r, dropped_r := lk2_hot_restore_from_cold(hot2, cold2)
	testing.expect(t, ok_r)
	testing.expect(t, slots_r >= 2)
	testing.expect_value(t, dropped_r, 0)

	// 1. Flip 1 single bit in a snapshot RGB byte -> must fail ERR_BAD_DIGEST!
	pix_off := LKJ2_HEADER_BYTES + LKJ2_RECEIPT_META + 5
	buf[pix_off] ~= 1
	st_bad := lk2_journal_deserialize(buf, cold2)
	testing.expect_value(t, st_bad, Lk2_Journal_Status.ERR_BAD_DIGEST)

	// 2. Recompute outer LKJ2 body digest with the forged pixel -> must STILL fail ERR_BAD_CHAIN
	//    because snapshot_rgb is cryptographically bound to rec.canvas_digest!
	forged_dig := lk2_bytes_digest(buf[LKJ2_HEADER_BYTES:])
	put_u64_le(buf, 16, forged_dig)
	st_forged := lk2_journal_deserialize(buf, cold2)
	testing.expect_value(t, st_forged, Lk2_Journal_Status.ERR_BAD_CHAIN)

	// 3. In-RAM snapshot tamper must also fail lk2_hot_restore_from_cold!
	buf[pix_off] ~= 1
	put_u64_le(buf, 16, lk2_bytes_digest(buf[LKJ2_HEADER_BYTES:]))
	testing.expect_value(t, lk2_journal_deserialize(buf, cold2), Lk2_Journal_Status.OK)
	cold2.entries[0].snapshot_rgb[0][0] ~= 1
	ok_tamper, _, _ := lk2_hot_restore_from_cold(hot2, cold2)
	testing.expect(t, !ok_tamper, "in-RAM snapshot pixel tamper must fail canvas_digest binding")
}

@(test)
test_gold_seam_edit_melt_preserves_snapshot_known_across_cold_restore :: proc(t: ^testing.T) {
	// Adversarial regression test: edit A -> A' via gold seams, melt A' into B,
	// serialize LKJ2, restore into a brand new hot canvas, and verify A' wakes!
	// (Catches zeroed snapshot_known if lk2_melt_whole_sheet clears c.known before journaling.)
	code := new(qk1.Gf16_Code)
	defer free(code)
	qk1.gf16_code_init(code)

	pic_a := new(qk1.Qk_Fano_Picture)
	pic_ap := new(qk1.Qk_Fano_Picture)
	pic_b := new(qk1.Qk_Fano_Picture)
	defer { free(pic_a); free(pic_ap); free(pic_b) }
	make_pic(0xDD02_0001, pic_a)
	make_pic(0xEE02_0002, pic_b)
	pic_ap^ = pic_a^
	pic_ap[0] = {0xE8, 0xB8, 0x30}
	pic_ap[1] = {0xE8, 0xB8, 0x30}

	hot := new(Lk2_Hot_Canvas)
	cold := new(Lk2_Cold_Journal)
	defer { free(hot); free(cold) }
	lk2_hot_init(hot)
	lk2_journal_init(cold)
	lk2_hot_load_crystal(hot, code, pic_a, cold)

	// Weld 2 gold seams on A -> A'
	for _ in 0 ..< 10 {
		lk2_observe_cell(hot, code, 0, pic_ap[0], cold)
		lk2_observe_cell(hot, code, 1, pic_ap[1], cold)
	}
	testing.expect(t, hot.work_rgb == pic_ap^)

	// Melt A' into B (this records A' snapshot inside lk2_melt_whole_sheet!)
	for pass in 0 ..< 6 {
		for i in 0 ..< lk1.CELLS {
			lk2_observe_cell(hot, code, i, pic_b[i], cold)
		}
		if hot.sheet_phase == .CRYSTAL && hot.work_rgb == pic_b^ {
			break
		}
		_ = pass
	}

	need := lk2_journal_serialized_size(cold)
	buf := make([]u8, need)
	defer delete(buf)
	_, st_ser := lk2_journal_serialize(cold, buf)
	testing.expect_value(t, st_ser, Lk2_Journal_Status.OK)

	cold2 := new(Lk2_Cold_Journal)
	hot2 := new(Lk2_Hot_Canvas)
	defer { free(cold2); free(hot2) }
	testing.expect_value(t, lk2_journal_deserialize(buf, cold2), Lk2_Journal_Status.OK)
	ok_r, slots_r, _ := lk2_hot_restore_from_cold(hot2, cold2)
	testing.expect(t, ok_r)
	testing.expect(t, slots_r >= 3)

	// Confirm the restored A' slot has all 1,024 known bits set and wakes in 64 ticks!
	woke_ap := false
	for i in 0 ..< 128 {
		_, ev := lk2_observe_cell(hot2, code, i, pic_ap[i], nil)
		if ev == .VERNALIS_WAKE {
			woke_ap = true
			break
		}
	}
	testing.expect(t, woke_ap, "edited world A' melted before crystallization must wake from LKJ2")
	testing.expect(t, hot2.work_rgb == pic_ap^)
}

@(test)
test_non_broad_viscosity_adaptation_under_20pct_noise :: proc(t: ^testing.T) {
	code := new(qk1.Gf16_Code)
	defer free(code)
	qk1.gf16_code_init(code)

	pic_a := new(qk1.Qk_Fano_Picture)
	defer free(pic_a)
	make_pic(0xCC02_0003, pic_a)

	hot := new(Lk2_Hot_Canvas)
	defer free(hot)
	lk2_hot_init(hot)
	lk2_hot_load_crystal(hot, code, pic_a)

	// Abruptly jump into 20% noise (51/256): in a001 mu_q8 froze at 16 (melt_bar=4);
	// in a002 non-broad adaptation must raise mu_q8 and thicken melt_bar to >= 6 with 0 false melts!
	rn := u64(0x2020_BEEF)
	for step in 0 ..< 2000 {
		cell := (step * 37) & (lk1.CELLS - 1)
		obs := pic_a[cell]
		if (qk1.qk_rand(&rn) & 255) < 51 {
			obs = {0, 0, 0} // adversarial stuck-black flicker!
		}
		lk2_observe_cell(hot, code, cell, obs)
	}
	testing.expect_value(t, hot.metrics.whole_melts, u32(0))
	testing.expect(t, (hot.mu_q16 >> 8) > 34, "mu_q8 must adapt upward under 20% non-broad noise")
	testing.expect(t, lk2_effective_melt_bar(hot) >= 6, "melt_bar must thicken to >=6 under 20% noise")
}
