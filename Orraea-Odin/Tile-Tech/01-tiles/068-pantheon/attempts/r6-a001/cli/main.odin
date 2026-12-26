package main

import "core:fmt"
import "core:math/bits"
import "core:os"
import "core:slice"
import "core:strings"
import "core:time"
import r6 "../src"
import holo "../../../../holo/src"

DEFAULT_OUT_DIR :: "C:\\orraea-odin-target\\pantheon\\runs\\r6-a001"

append_rec :: proc(buf: ^[dynamic]u8, ch: ^r6.R6_Chain, rec: ^r6.R6_Receipt_64) {
	r6.r6_receipt_seal(ch, rec)
	bytes := transmute([64]u8)rec^
	append(buf, ..bytes[:])
}

pct_ns :: proc(s: []i64, pct: int) -> i64 {
	if len(s) == 0 { return 0 }
	idx := (len(s) * pct) / 100
	if idx >= len(s) { idx = len(s) - 1 }
	return s[idx]
}

rand_key_for_bank :: proc(router: ^holo.Holo_SDM16, rng: ^r6.R6_Rng, target_bank: int) -> holo.Holo_Vec {
	for {
		k: holo.Holo_Vec
		for w in 0 ..< holo.HOLO_WORDS { k[w] = r6.r6_rng_next(rng) }
		b, _, _ := holo.holo_sdm16_route(router, k)
		if b == target_bank { return k }
	}
}

// Compute +/-32 delta that always flips the sign of frames[0][lane] (16 bipolar items -> odd sum in [-16,16]).
flip_bitlane_stealth :: proc(db: ^r6.R6_HoloDB, bank, lane: int) {
	idx := bank * (r6.R6_SLOTS * db.dim) + lane
	if db.frames[idx] >= 0 {
		db.frames[idx] -= 32
	} else {
		db.frames[idx] += 32
	}
}

main :: proc() {
	args := os.args[1:]
	if len(args) >= 2 && args[0] == "--verify-snapshot" {
		ok, root, count := r6.r6_verify_chain_file(args[1])
		if !ok {
			fmt.eprintf("SNAPSHOT_VERIFY_FAIL path=%s count=%d root=0x%016x\n", args[1], count, root)
			os.exit(4)
		}
		fmt.printf("SNAPSHOT_VERIFY_OK path=%s count=%d root=0x%016x\n", args[1], count, root)
		os.exit(0)
	}

	out_dir := DEFAULT_OUT_DIR
	for i := 0; i + 1 < len(args); i += 1 {
		if args[i] == "--out-dir" { out_dir = args[i + 1] }
	}
	_ = os.make_directory(out_dir)

	codec: r6.R6_Bch_Codec
	r6.r6_bch_codec_init(&codec)

	dbs := make([]r6.R6_HoloDB, 5)
	defer delete(dbs)
	isomers := [5]r6.R6_Isomer{
		.HOLO_SDM_ONLY, .ISO_A_SDM_BCH, .ISO_B_WV_HOLO,
		.ISO_C_COMPACT_4X16, .ISO_D_BITLANE_HEAL,
	}
	iso_names := [5]string{
		"HOLO_SDM_ONLY", "ISO_A_SDM_BCH", "ISO_B_WV_HOLO",
		"ISO_C_COMPACT_4X16", "ISO_D_BITLANE_HEAL",
	}

	ch := r6.R6_Chain{root = r6.R6_ORIGIN}
	recs: [dynamic]u8
	defer delete(recs)

	// =========================================================================
	// R6-G1 · Codebook-Free Arbitrary-Payload Superposition (20 trials x K)
	// =========================================================================
	ks := [6]int{1, 2, 3, 5, 8, 16}
	g1_ok: [5][6]int
	rng_g1 := r6.R6_Rng{0x6100_2026_1224}

	for ki in 0 ..< 6 {
		k := ks[ki]
		for _ in 0 ..< 20 {
			for ai in 0 ..< 5 { r6.r6_db_init(&dbs[ai], isomers[ai]) }
			keys: [16]holo.Holo_Vec
			vals: [16]u64
			for i in 0 ..< k {
				keys[i] = rand_key_for_bank(&dbs[4].router, &rng_g1, 0)
				vals[i] = r6.r6_rng_next(&rng_g1) & r6.R6_DATA_MASK51
				for ai in 0 ..< 5 { _, _, _ = r6.r6_upsert(&dbs[ai], &codec, keys[i], vals[i]) }
			}
			for ai in 0 ..< 5 {
				all_ok := true
				for i in 0 ..< k {
					g := r6.r6_get(&dbs[ai], &codec, keys[i])
					if g.status != .OK_CLEAN || g.payload51 != vals[i] { all_ok = false; break }
				}
				if all_ok { g1_ok[ai][ki] += 1 }
			}
		}
		rec := r6.R6_Receipt_64{
			isomer_id    = .ISO_D_BITLANE_HEAL,
			status       = .OK_CLEAN,
			records_live = u16(k),
			reads_exact  = u32(g1_ok[4][ki]),
			silent_wrong = u32(20 - g1_ok[1][ki]),
		}
		append_rec(&recs, &ch, &rec)
	}

	// =========================================================================
	// R6-G2 · Exact Superposed CRUD (16 banks x 16 slots = 256, 500 upserts, 100 deletes)
	// =========================================================================
	rng_g2 := r6.R6_Rng{0x6200_2026_1224}
	g2_ok: [3]int // ISO_B, ISO_C, ISO_D
	g2_del_ok: [3]int
	crud_isos := [3]int{2, 3, 4}
	for ci in 0 ..< 3 { r6.r6_db_init(&dbs[crud_isos[ci]], isomers[crud_isos[ci]]) }

	keys256: [256]holo.Holo_Vec
	vals256: [256]u64
	live256: [256]bool
	for b in 0 ..< 16 {
		for s in 0 ..< 16 {
			idx := b * 16 + s
			keys256[idx] = rand_key_for_bank(&dbs[4].router, &rng_g2, b)
			vals256[idx] = r6.r6_rng_next(&rng_g2) & r6.R6_DATA_MASK51
			live256[idx] = true
			for ci in 0 ..< 3 { _, _, _ = r6.r6_upsert(&dbs[crud_isos[ci]], &codec, keys256[idx], vals256[idx]) }
		}
	}
	// 500 random in-place upserts
	for _ in 0 ..< 500 {
		idx := int(r6.r6_rng_below(&rng_g2, 256))
		nv := r6.r6_rng_next(&rng_g2) & r6.R6_DATA_MASK51
		vals256[idx] = nv
		for ci in 0 ..< 3 { _, _, _ = r6.r6_upsert(&dbs[crud_isos[ci]], &codec, keys256[idx], nv) }
	}
	// 100 deletes -> verify KEY_NOT_FOUND
	for d in 0 ..< 100 {
		idx := d * 2
		live256[idx] = false
		for ci in 0 ..< 3 {
			_, _, _ = r6.r6_delete(&dbs[crud_isos[ci]], keys256[idx])
			gd := r6.r6_get(&dbs[crud_isos[ci]], &codec, keys256[idx])
			if (gd.flags & r6.R6_FLAG_KEY_NOT_FOUND) != 0 { g2_del_ok[ci] += 1 }
		}
	}
	// Re-insert 50 of the deleted keys
	for d in 0 ..< 50 {
		idx := d * 2
		live256[idx] = true
		vals256[idx] = r6.r6_rng_next(&rng_g2) & r6.R6_DATA_MASK51
		for ci in 0 ..< 3 { _, _, _ = r6.r6_upsert(&dbs[crud_isos[ci]], &codec, keys256[idx], vals256[idx]) }
	}
	for ci in 0 ..< 3 {
		ok_cnt := 0
		for idx in 0 ..< 256 {
			if !live256[idx] { continue }
			g := r6.r6_get(&dbs[crud_isos[ci]], &codec, keys256[idx])
			if g.status == .OK_CLEAN && g.payload51 == vals256[idx] { ok_cnt += 1 }
		}
		g2_ok[ci] = ok_cnt
		rec := r6.R6_Receipt_64{
			isomer_id     = isomers[crud_isos[ci]],
			status        = .OK_CLEAN,
			n_banks       = 16,
			records_live  = dbs[crud_isos[ci]].total_live,
			upserts_done  = dbs[crud_isos[ci]].upserts,
			reads_exact   = u32(ok_cnt),
			storage_bytes = r6.r6_db_storage_bytes(&dbs[crud_isos[ci]]),
		}
		append_rec(&recs, &ch, &rec)
	}

	// =========================================================================
	// R6-G3 · Closing walshveil N15 at 100% Fill (k=16, 100 trials x 3 attacks)
	// =========================================================================
	g3_b_sil: [3]int
	g3_c_det: [3]int
	g3_c_sil: [3]int
	g3_d_det: [3]int
	g3_d_sil: [3]int
	g3_d_healed: [3]int
	rng_g3 := r6.R6_Rng{0x6300_2026_1224}
	atk_names := [3]string{"coarsen_low4", "stealth_1lane_32", "stealth_2lane_32"}

	for atk in 0 ..< 3 {
		for _ in 0 ..< 100 {
			for ci in 0 ..< 3 { r6.r6_db_init(&dbs[crud_isos[ci]], isomers[crud_isos[ci]]) }
			keys: [16]holo.Holo_Vec
			vals: [16]u64
			for i in 0 ..< 16 {
				keys[i] = rand_key_for_bank(&dbs[4].router, &rng_g3, 0)
				vals[i] = r6.r6_rng_next(&rng_g3) & r6.R6_DATA_MASK51
				for ci in 0 ..< 3 { _, _, _ = r6.r6_upsert(&dbs[crud_isos[ci]], &codec, keys[i], vals[i]) }
			}
			// Inject attack on bank 0 frame 0
			switch atk {
			case 0: // N15 coarsened frame: zero low 4 bits of frame 0 lanes
				for ci in 0 ..< 3 {
					d := dbs[crud_isos[ci]].dim
					for j in 0 ..< d { dbs[crud_isos[ci]].frames[j] &= ~i64(0x0F) }
				}
			case 1: // Stealth 1-lane +/-32 tamper on data lane (divides evenly by 16 -> left == 0!)
				dl := int(codec.data_cols[0])
				flip_bitlane_stealth(&dbs[2], 0, dl)
				dbs[3].frames[0] += 32
				flip_bitlane_stealth(&dbs[4], 0, dl)
			case 2: // Stealth 2-lane +/-32 tamper on data lanes
				dl0 := int(codec.data_cols[0])
				dl1 := int(codec.data_cols[1])
				flip_bitlane_stealth(&dbs[2], 0, dl0)
				flip_bitlane_stealth(&dbs[2], 0, dl1)
				dbs[3].frames[0] += 32; dbs[3].frames[1] -= 32
				flip_bitlane_stealth(&dbs[4], 0, dl0)
				flip_bitlane_stealth(&dbs[4], 0, dl1)
			}

			// ISO_B: silent wrong?
			b_wrong := false
			for i in 0 ..< 16 {
				g := r6.r6_get(&dbs[2], &codec, keys[i])
				if g.status == .OK_CLEAN && g.payload51 != vals[i] { b_wrong = true; break }
			}
			if b_wrong { g3_b_sil[atk] += 1 }

			// ISO_C: detected (0 silent wrong)?
			c_det := false; c_wrong := false
			for i in 0 ..< 16 {
				g := r6.r6_get(&dbs[3], &codec, keys[i])
				if g.status == .CAUGHT_TAMPER_REFUSED { c_det = true }
				else if g.payload51 != vals[i] { c_wrong = true }
			}
			if c_det && !c_wrong { g3_c_det[atk] += 1 }
			if c_wrong { g3_c_sil[atk] += 1 }

			// ISO_D: detected AND healed all 16/16?
			d_det := false; d_wrong := false; d_heal_cnt := 0
			for i in 0 ..< 16 {
				g := r6.r6_get(&dbs[4], &codec, keys[i])
				if g.status == .CAUGHT_TAMPER_REFUSED { d_det = true }
				else if g.status == .OK_HEALED_ALL && g.payload51 == vals[i] { d_det = true; d_heal_cnt += 1 }
				else if g.payload51 != vals[i] { d_wrong = true }
			}
			if d_det && !d_wrong { g3_d_det[atk] += 1 }
			if d_wrong { g3_d_sil[atk] += 1 }
			if d_heal_cnt == 16 { g3_d_healed[atk] += 1 }
		}
		rec := r6.R6_Receipt_64{
			isomer_id     = .ISO_D_BITLANE_HEAL,
			status        = .OK_HEALED_ALL if g3_d_healed[atk] == 100 else .CAUGHT_TAMPER_REFUSED,
			bch_repaired  = u32(g3_d_healed[atk]),
			tamper_caught = u32(g3_d_det[atk]),
			silent_wrong  = u32(g3_d_sil[atk]),
			aux_digest    = u64(atk),
		}
		append_rec(&recs, &ch, &rec)
	}

	// =========================================================================
	// R6-G4 · Mandatory Red-Marker Controls: 3-lane refuse & 4-lane wt-6 miscorrect
	// =========================================================================
	g4_3l_refused := 0
	g4_3l_silent := 0
	rng_g4 := r6.R6_Rng{0x6400_2026_1224}
	for _ in 0 ..< 50 {
		r6.r6_db_init(&dbs[4], .ISO_D_BITLANE_HEAL)
		keys: [16]holo.Holo_Vec
		vals: [16]u64
		for i in 0 ..< 16 {
			keys[i] = rand_key_for_bank(&dbs[4].router, &rng_g4, 0)
			vals[i] = r6.r6_rng_next(&rng_g4) & r6.R6_DATA_MASK51
			_, _, _ = r6.r6_upsert(&dbs[4], &codec, keys[i], vals[i])
		}
		// Pick 3 distinct lanes -> weight-3 stealth tamper (beyond t=2!)
		l0 := int(r6.r6_rng_below(&rng_g4, 64))
		l1 := (l0 + 7) & 63
		l2 := (l0 + 19) & 63
		flip_bitlane_stealth(&dbs[4], 0, l0)
		flip_bitlane_stealth(&dbs[4], 0, l1)
		flip_bitlane_stealth(&dbs[4], 0, l2)
		ref := false; sil := false
		for i in 0 ..< 16 {
			g := r6.r6_get(&dbs[4], &codec, keys[i])
			if g.status == .CAUGHT_TAMPER_REFUSED { ref = true }
			else if g.payload51 != vals[i] { sil = true }
		}
		if ref && !sil { g4_3l_refused += 1 }
		if sil { g4_3l_silent += 1 }
	}
	// 4-lane adversarial weight-6 BCH64 codeword subset
	r6.r6_db_init(&dbs[4], .ISO_D_BITLANE_HEAL)
	k4 := rand_key_for_bank(&dbs[4].router, &rng_g4, 0)
	v4 := r6.r6_rng_next(&rng_g4) & r6.R6_DATA_MASK51
	_, _, _ = r6.r6_upsert(&dbs[4], &codec, k4, v4)
	cw6 := r6.r6_find_wt6_codeword(&codec, &rng_g4)
	m := cw6
	for _ in 0 ..< 4 {
		b := bits.count_trailing_zeros(m); m &= m - 1
		flip_bitlane_stealth(&dbs[4], 0, int(b))
	}
	g4_4l := r6.r6_get(&dbs[4], &codec, k4)
	g4_4l_miscorrect := (g4_4l.status == .OK_HEALED_ALL && g4_4l.payload51 != v4)
	g4_4l_oob := ((g4_4l.flags & r6.R6_FLAG_LANE_OOB) != 0)

	rec_g4 := r6.R6_Receipt_64{
		isomer_id     = .ISO_D_BITLANE_HEAL,
		status        = .CAUGHT_TAMPER_REFUSED,
		tamper_caught = u32(g4_3l_refused),
		silent_wrong  = u32(g4_3l_silent),
		aux_digest    = u64(1 if g4_4l_miscorrect else 0) | (u64(1 if g4_4l_oob else 0) << 1),
	}
	append_rec(&recs, &ch, &rec_g4)

	// =========================================================================
	// R6-G6 · Native p50/p95 timings (outside receipt chain!)
	// =========================================================================
	TN :: 128
	tc_get, tc_ups, td_get, td_ups: [TN]i64
	r6.r6_db_init(&dbs[3], .ISO_C_COMPACT_4X16)
	r6.r6_db_init(&dbs[4], .ISO_D_BITLANE_HEAL)
	tk := rand_key_for_bank(&dbs[4].router, &rng_g4, 0)
	_, _, _ = r6.r6_upsert(&dbs[3], &codec, tk, 0xABCDE)
	_, _, _ = r6.r6_upsert(&dbs[4], &codec, tk, 0xABCDE)
	for i in 0 ..< TN {
		sw := time.tick_now()
		for _ in 0 ..< 100 { _ = r6.r6_get(&dbs[3], &codec, tk) }
		tc_get[i] = time.duration_nanoseconds(time.tick_since(sw)) / 100

		sw = time.tick_now()
		for j in 0 ..< 100 { _, _, _ = r6.r6_upsert(&dbs[3], &codec, tk, u64(j)) }
		tc_ups[i] = time.duration_nanoseconds(time.tick_since(sw)) / 100

		sw = time.tick_now()
		for _ in 0 ..< 100 { _ = r6.r6_get(&dbs[4], &codec, tk) }
		td_get[i] = time.duration_nanoseconds(time.tick_since(sw)) / 100

		sw = time.tick_now()
		for j in 0 ..< 100 { _, _, _ = r6.r6_upsert(&dbs[4], &codec, tk, u64(j)) }
		td_ups[i] = time.duration_nanoseconds(time.tick_since(sw)) / 100
	}
	slice.sort(tc_get[:]); slice.sort(tc_ups[:]); slice.sort(td_get[:]); slice.sort(td_ups[:])

	// Write binary receipt chain + JSON summary
	bin_path := strings.concatenate({out_dir, "\\r6_receipts.bin"}, context.temp_allocator)
	_ = os.write_entire_file(bin_path, recs[:])

	b := strings.builder_make(context.temp_allocator)
	fmt.sbprintf(&b, "{{\n")
	fmt.sbprintf(&b, "  \"attempt\": \"r6-a001\",\n")
	fmt.sbprintf(&b, "  \"receipt_count\": %d,\n", ch.tick)
	fmt.sbprintf(&b, "  \"chain_root\": \"0x%016x\",\n", ch.root)
	fmt.sbprintf(&b, "  \"receipts_bin_bytes\": %d,\n", len(recs))
	fmt.sbprintf(&b, "  \"structs\": {{\n")
	fmt.sbprintf(&b, "    \"R6_Receipt_64\": %d,\n", size_of(r6.R6_Receipt_64))
	fmt.sbprintf(&b, "    \"R6_Bch_Codec\": %d,\n", size_of(r6.R6_Bch_Codec))
	fmt.sbprintf(&b, "    \"Holo_SDM16\": %d,\n", size_of(holo.Holo_SDM16))
	fmt.sbprintf(&b, "    \"ISO_C_storage_bytes\": %d,\n", r6.r6_db_storage_bytes(&dbs[3]))
	fmt.sbprintf(&b, "    \"ISO_D_storage_bytes\": %d\n", r6.r6_db_storage_bytes(&dbs[4]))
	fmt.sbprintf(&b, "  }},\n")
	fmt.sbprintf(&b, "  \"g1_superposition\": {{\n")
	for ai in 0 ..< 5 {
		comma := "," if ai < 4 else ""
		fmt.sbprintf(&b, "    \"%s\": [%d, %d, %d, %d, %d, %d]%s\n",
			iso_names[ai], g1_ok[ai][0], g1_ok[ai][1], g1_ok[ai][2], g1_ok[ai][3], g1_ok[ai][4], g1_ok[ai][5], comma)
	}
	fmt.sbprintf(&b, "  }},\n")
	fmt.sbprintf(&b, "  \"g2_crud\": {{\n")
	fmt.sbprintf(&b, "    \"iso_b_live_ok\": %d, \"iso_c_live_ok\": %d, \"iso_d_live_ok\": %d,\n", g2_ok[0], g2_ok[1], g2_ok[2])
	fmt.sbprintf(&b, "    \"iso_b_del_ok\": %d, \"iso_c_del_ok\": %d, \"iso_d_del_ok\": %d\n", g2_del_ok[0], g2_del_ok[1], g2_del_ok[2])
	fmt.sbprintf(&b, "  }},\n")
	fmt.sbprintf(&b, "  \"g3_n15_stealth\": {{\n")
	for atk in 0 ..< 3 {
		comma := "," if atk < 2 else ""
		fmt.sbprintf(&b, "    \"%s\": {{\"b_silent\": %d, \"c_det\": %d, \"c_silent\": %d, \"d_det\": %d, \"d_silent\": %d, \"d_healed_all16\": %d}}%s\n",
			atk_names[atk], g3_b_sil[atk], g3_c_det[atk], g3_c_sil[atk], g3_d_det[atk], g3_d_sil[atk], g3_d_healed[atk], comma)
	}
	fmt.sbprintf(&b, "  }},\n")
	fmt.sbprintf(&b, "  \"g4_controls\": {{\n")
	fmt.sbprintf(&b, "    \"three_lane_refused\": %d, \"three_lane_silent\": %d,\n", g4_3l_refused, g4_3l_silent)
	fmt.sbprintf(&b, "    \"four_lane_miscorrected\": %s, \"four_lane_oob_flagged\": %s\n",
		"true" if g4_4l_miscorrect else "false", "true" if g4_4l_oob else "false")
	fmt.sbprintf(&b, "  }},\n")
	fmt.sbprintf(&b, "  \"timings_ns\": {{\n")
	fmt.sbprintf(&b, "    \"iso_c_get_p50_ns\": %d, \"iso_c_get_p95_ns\": %d,\n", pct_ns(tc_get[:], 50), pct_ns(tc_get[:], 95))
	fmt.sbprintf(&b, "    \"iso_c_upsert_p50_ns\": %d, \"iso_c_upsert_p95_ns\": %d,\n", pct_ns(tc_ups[:], 50), pct_ns(tc_ups[:], 95))
	fmt.sbprintf(&b, "    \"iso_d_get_p50_ns\": %d, \"iso_d_get_p95_ns\": %d,\n", pct_ns(td_get[:], 50), pct_ns(td_get[:], 95))
	fmt.sbprintf(&b, "    \"iso_d_upsert_p50_ns\": %d, \"iso_d_upsert_p95_ns\": %d\n", pct_ns(td_ups[:], 50), pct_ns(td_ups[:], 95))
	fmt.sbprintf(&b, "  }}\n")
	fmt.sbprintf(&b, "}}\n")

	sum_path := strings.concatenate({out_dir, "\\R6-SUMMARY.json"}, context.temp_allocator)
	_ = os.write_entire_file(sum_path, transmute([]u8)strings.to_string(b))

	fmt.printf("R6_RUN_OK receipts=%d bytes=%d root=0x%016x\n", ch.tick, len(recs), ch.root)
	for ai in 0 ..< 5 {
		fmt.printf("G1 %s: [%d,%d,%d,%d,%d,%d]/20\n", iso_names[ai], g1_ok[ai][0], g1_ok[ai][1], g1_ok[ai][2], g1_ok[ai][3], g1_ok[ai][4], g1_ok[ai][5])
	}
	fmt.printf("G2 CRUD: live_ok=[%d,%d,%d]/206 del_ok=[%d,%d,%d]/100\n", g2_ok[0], g2_ok[1], g2_ok[2], g2_del_ok[0], g2_del_ok[1], g2_del_ok[2])
	for atk in 0 ..< 3 {
		fmt.printf("G3 %s: B_sil=%d C(det=%d,sil=%d) D(det=%d,sil=%d,heal16=%d)\n",
			atk_names[atk], g3_b_sil[atk], g3_c_det[atk], g3_c_sil[atk], g3_d_det[atk], g3_d_sil[atk], g3_d_healed[atk])
	}
	fmt.printf("G4 3L: ref=%d/50 sil=%d | 4L: miscorrect=%v oob=%v\n", g4_3l_refused, g4_3l_silent, g4_4l_miscorrect, g4_4l_oob)
}
