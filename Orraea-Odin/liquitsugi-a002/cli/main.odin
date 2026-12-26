package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import lk2 "../src"
import lk1 "../../liquitsugi-a001/src"
import qk1 "../../quantsugi-a001/src"
import qk2 "../../quantsugi-a002/src"

// Scientific harness for LIQUITSUGI-A002 (Tile #101):
//   L2-1: Hot/Cold Memory & Sparse LKJ2 Disk Serialization (actual write/wipe/reload from disk + tamper reject)
//   L2-2: Full Paradox & Lifecycle Parity (gold seams, 64-tick Vernalis wake, wake quarantine, E_8 armor)
//   L2-3: Non-Broad Viscosity Adaptation vs. Frozen a001 under BOTH Random-RGB AND Stuck-Black Flicker (0..25%)

make_picture :: proc(seed: u64, out: ^qk1.Qk_Fano_Picture) {
	r := seed
	for i in 0 ..< lk1.CELLS {
		z := qk1.qk_rand(&r)
		out[i] = {u8(z), u8(z >> 8), u8(z >> 16)}
	}
}

teach_hot :: proc(c: ^lk2.Lk2_Hot_Canvas, code: ^qk1.Gf16_Code, target: ^qk1.Qk_Fano_Picture, journal: ^lk2.Lk2_Cold_Journal) -> (ticks: u64, woke: bool) {
	t0 := c.tick
	for pass in 0 ..< 8 {
		for i in 0 ..< lk1.CELLS {
			_, ev := lk2.lk2_observe_cell(c, code, i, target[i], journal)
			if ev == .VERNALIS_WAKE { woke = true }
			if c.sheet_phase == .CRYSTAL && c.work_rgb == target^ {
				return c.tick - t0, woke
			}
		}
		_ = pass
	}
	return c.tick - t0, woke
}

main :: proc() {
	out_path := "C:\\orraea-odin-target\\liquitsugi-a002\\liquitsugi-a002-results.json"
	journal_path := "C:\\orraea-odin-target\\liquitsugi-a002\\cold_journal.lkj2"
	if len(os.args) > 1 { out_path = os.args[1] }
	if len(os.args) > 2 { journal_path = os.args[2] }

	b: strings.Builder
	strings.builder_init(&b)
	defer strings.builder_destroy(&b)

	code := new(qk1.Gf16_Code)
	defer free(code)
	qk1.gf16_code_init(code)

	sched := new(qk2.Fano_Chromatic_Schedule)
	defer free(sched)
	qk2.qk2_build_fano_chromatic_schedule(sched)

	pic_a := new(qk1.Qk_Fano_Picture)
	pic_b := new(qk1.Qk_Fano_Picture)
	pic_c := new(qk1.Qk_Fano_Picture)
	pic_a_edit := new(qk1.Qk_Fano_Picture)
	defer { free(pic_a); free(pic_b); free(pic_c); free(pic_a_edit) }

	make_picture(0xAAAA_0001, pic_a)
	make_picture(0xBBBB_0002, pic_b)
	make_picture(0xCCCC_0003, pic_c)
	pic_a_edit^ = pic_a^
	handle_rgb := [lk1.COLOURS]u8{0xE8, 0xB8, 0x30}
	for dy in 0 ..< 4 {
		for dx in 0 ..< 4 {
			pic_a_edit[qk1.cell_index(10 + dx, 10 + dy)] = handle_rgb
		}
	}

	fmt.sbprintln(&b, "{")
	fmt.sbprintln(&b, `  "experiment": "liquitsugi-a002",`)
	fmt.sbprintln(&b, `  "tile_index": 101,`)
	fmt.sbprintln(&b, `  "predecessor": "liquitsugi-a001",`)
	fmt.sbprintln(&b, `  "authority": "proposed",`)
	fmt.sbprintln(&b, `  "qualification": "HOLD",`)

	// =========================================================================
	// L2-1 & L2-2: Hot/Cold Lifecycle, Disk LKJ2 Serialization & Wake Restore
	// =========================================================================
	hot := new(lk2.Lk2_Hot_Canvas)
	cold := new(lk2.Lk2_Cold_Journal)
	defer { free(hot); free(cold) }
	lk2.lk2_hot_init(hot)
	lk2.lk2_journal_init(cold)
	lk2.lk2_hot_load_crystal(hot, code, pic_a, cold)

	t_learn_b, _ := teach_hot(hot, code, pic_b, cold)
	t_learn_c, _ := teach_hot(hot, code, pic_c, cold)
	t_wake_a, woke_a := teach_hot(hot, code, pic_a, cold)
	t_wake_b, woke_b := teach_hot(hot, code, pic_b, cold)

	// Return to A' with 2 probed handle cells -> quarantine on wake + 16 gold seams + 12x12 RAM heal!
	woke_ap := false
	quar_on_wake := 0
	for step in 0 ..< 2048 {
		cell := (step * 17) & (lk1.CELLS - 1)
		if step == 36 { cell = qk1.cell_index(10, 10) }
		if step == 44 { cell = qk1.cell_index(11, 10) }
		_, ev := lk2.lk2_observe_cell(hot, code, cell, pic_a_edit[cell], cold)
		if ev == .VERNALIS_WAKE {
			woke_ap = true
			_, _, _, quar_on_wake = lk2.lk2_phase_counts(hot)
			break
		}
	}
	for _ in 0 ..< 10 {
		for dy in 0 ..< 4 {
			for dx in 0 ..< 4 {
				cell := qk1.cell_index(10 + dx, 10 + dy)
				lk2.lk2_observe_cell(hot, code, cell, pic_a_edit[cell], cold)
			}
		}
	}
	_, _, gold_ap, _ := lk2.lk2_phase_counts(hot)
	ap_exact := (hot.work_rgb == pic_a_edit^)

	r_dmg := u64(0x9999_1212)
	qk1.qk_fano_hurt_rect(&hot.sheet, .SCRIBBLE, 6, 6, 12, 12, &r_dmg)
	end_post, _ := lk2.lk2_heal_physical_damage(hot, code, sched)
	post_scribble_ok := (end_post == .WHOLE && hot.work_rgb == pic_a_edit^)

	// Serialize sparse LKJ2 to disk, wipe RAM, reload strictly from disk, test tamper, wake A/B/C!
	sparse_bytes := lk2.lk2_journal_serialized_size(cold)
	dense_equiv_bytes := cold.len * size_of(lk1.Lk_Journal_Entry)
	wire := make([]u8, sparse_bytes)
	defer delete(wire)
	t_ser := time.now()
	written, st_ser := lk2.lk2_journal_serialize(cold, wire)
	ser_us := time.duration_microseconds(time.since(t_ser))
	if st_ser != .OK || written != sparse_bytes {
		fmt.eprintln("LKJ2 serialize failed:", st_ser)
		os.exit(1)
	}
	if err := os.write_entire_file(journal_path, wire); err != nil {
		fmt.eprintln("LKJ2 write disk failed:", err)
		os.exit(1)
	}

	// Reload strictly from disk file!
	disk_bytes, err_read := os.read_entire_file_from_path(journal_path, context.allocator)
	if err_read != nil {
		fmt.eprintln("LKJ2 read disk failed:", err_read)
		os.exit(1)
	}
	defer delete(disk_bytes)

	cold_disk := new(lk2.Lk2_Cold_Journal)
	hot_disk := new(lk2.Lk2_Hot_Canvas)
	defer { free(cold_disk); free(hot_disk) }
	t_des := time.now()
	st_des := lk2.lk2_journal_deserialize(disk_bytes, cold_disk)
	des_us := time.duration_microseconds(time.since(t_des))
	ok_restore, slots_restored, dropped := lk2.lk2_hot_restore_from_cold(hot_disk, cold_disk)

	// 1-bit disk tamper rejection test (both receipt bit and snapshot RGB pixel bit!)
	disk_bytes[40] ~= 1
	st_tamper_rec := lk2.lk2_journal_deserialize(disk_bytes, cold_disk)
	disk_bytes[40] ~= 1
	disk_bytes[len(disk_bytes) - 16] ~= 1
	st_tamper_pix := lk2.lk2_journal_deserialize(disk_bytes, cold_disk)
	disk_bytes[len(disk_bytes) - 16] ~= 1

	// Re-deserialize clean then tamper a snapshot pixel in RAM -> must fail canvas_digest binding!
	_ = lk2.lk2_journal_deserialize(disk_bytes, cold_disk)
	cold_disk.entries[0].snapshot_rgb[0][0] ~= 1
	hot_tamper := new(lk2.Lk2_Hot_Canvas)
	defer free(hot_tamper)
	ram_tamper_rejected := false
	if ok_t, _, _ := lk2.lk2_hot_restore_from_cold(hot_tamper, cold_disk); !ok_t {
		ram_tamper_rejected = true
	}
	cold_disk.entries[0].snapshot_rgb[0][0] ~= 1

	// Wake A, B, C from disk-restored hot canvas (passing nil cold sink -> proves hot-only operation!)
	_, rw_a := teach_hot(hot_disk, code, pic_a, nil)
	rw_a_ok := (hot_disk.work_rgb == pic_a^)
	_, rw_b := teach_hot(hot_disk, code, pic_b, nil)
	rw_b_ok := (hot_disk.work_rgb == pic_b^)
	_, rw_c := teach_hot(hot_disk, code, pic_c, nil)
	rw_c_ok := (hot_disk.work_rgb == pic_c^)

	// Live PALADIN E_8(16) check on disk-restored latches
	orig_l := hot_disk.latch
	hot_disk.latch[0] += 3
	hot_disk.latch[2] -= 2
	e8_rep_st, _ := lk1.lk_armor_latches(&hot_disk.latch, hot_disk.latch_held, &hot_disk.metrics)
	e8_rep_ok := (e8_rep_st == .LATTICE_REPAIRED && hot_disk.latch == orig_l)
	hot_disk.latch[0] += 16
	hot_disk.latch[1] += 16
	e8_rej_st, _ := lk1.lk_armor_latches(&hot_disk.latch, hot_disk.latch_held, &hot_disk.metrics)
	hot_disk.latch = orig_l

	fmt.sbprintln(&b, `  "l2_1_hot_cold_storage": {`)
	fmt.sbprintf(&b, "    \"a001_canvas_bytes\": %d,\n", size_of(lk1.Lk_Canvas))
	fmt.sbprintf(&b, "    \"a002_hot_canvas_bytes\": %d,\n", size_of(lk2.Lk2_Hot_Canvas))
	fmt.sbprintf(&b, "    \"a002_cold_journal_struct_bytes\": %d,\n", size_of(lk2.Lk2_Cold_Journal))
	fmt.sbprintf(&b, "    \"journal_entries\": %d,\n", cold.len)
	fmt.sbprintf(&b, "    \"dense_entries_bytes\": %d,\n", dense_equiv_bytes)
	fmt.sbprintf(&b, "    \"sparse_lkj2_disk_bytes\": %d,\n", sparse_bytes)
	fmt.sbprintf(&b, "    \"serialize_us\": %d,\n", i64(ser_us))
	fmt.sbprintf(&b, "    \"deserialize_us\": %d,\n", i64(des_us))
	fmt.sbprintf(&b, "    \"disk_deserialize_status\": \"%v\",\n", st_des)
	fmt.sbprintf(&b, "    \"disk_restore_ok\": %v,\n", ok_restore)
	fmt.sbprintf(&b, "    \"disk_restore_slots\": %d,\n", slots_restored)
	fmt.sbprintf(&b, "    \"disk_restore_dropped\": %d,\n", dropped)
	fmt.sbprintf(&b, "    \"tamper_receipt_status\": \"%v\",\n", st_tamper_rec)
	fmt.sbprintf(&b, "    \"tamper_snapshot_pixel_status\": \"%v\",\n", st_tamper_pix)
	fmt.sbprintf(&b, "    \"tamper_in_ram_snapshot_rejected\": %v,\n", ram_tamper_rejected)
	fmt.sbprintf(&b, "    \"disk_restored_woke_a_b_c\": [%v, %v, %v],\n", rw_a && rw_a_ok, rw_b && rw_b_ok, rw_c && rw_c_ok)
	fmt.sbprintf(&b, "    \"e8_2lane_repaired\": %v,\n", e8_rep_ok)
	fmt.sbprintf(&b, "    \"e8_illegal_16_16_rejected\": %v\n", e8_rej_st == .LATTICE_REJECTED)
	fmt.sbprintln(&b, "  },")

	fmt.sbprintln(&b, `  "l2_2_lifecycle_and_gold_seams": {`)
	fmt.sbprintf(&b, "    \"learn_b_ticks\": %d,\n", t_learn_b)
	fmt.sbprintf(&b, "    \"learn_c_ticks\": %d,\n", t_learn_c)
	fmt.sbprintf(&b, "    \"wake_a_ticks\": %d,\n", t_wake_a)
	fmt.sbprintf(&b, "    \"wake_a_triggered\": %v,\n", woke_a)
	fmt.sbprintf(&b, "    \"wake_b_ticks\": %d,\n", t_wake_b)
	fmt.sbprintf(&b, "    \"wake_b_triggered\": %v,\n", woke_b)
	fmt.sbprintf(&b, "    \"wake_a_prime_triggered\": %v,\n", woke_ap)
	fmt.sbprintf(&b, "    \"wake_a_prime_quarantined_on_wake\": %d,\n", quar_on_wake)
	fmt.sbprintf(&b, "    \"wake_a_prime_gold_seams\": %d,\n", gold_ap)
	fmt.sbprintf(&b, "    \"wake_a_prime_exact\": %v,\n", ap_exact)
	fmt.sbprintf(&b, "    \"post_edit_12x12_scribble_healed_to_new\": %v\n", post_scribble_ok)
	fmt.sbprintln(&b, "  },")

	// =========================================================================
	// L2-3: Non-Broad Viscosity Adaptation vs. Frozen a001 (Random-RGB + Adversarial Stuck-Black Flicker!)
	// =========================================================================
	noise_pcts := [6]int{0, 5, 10, 15, 20, 25}
	noise_thr := [6]u64{0, 13, 26, 38, 51, 64}
	c_a1 := new(lk1.Lk_Canvas)
	c_a2 := new(lk2.Lk2_Hot_Canvas)
	defer { free(c_a1); free(c_a2) }

	fmt.sbprintln(&b, `  "l2_3_viscosity_vs_a001_stuck_black_flicker": [`)
	for pct, ni in noise_pcts {
		lk1.lk_canvas_init(c_a1)
		lk1.lk_canvas_load_crystal(c_a1, code, pic_a)
		lk2.lk2_hot_init(c_a2)
		lk2.lk2_hot_load_crystal(c_a2, code, pic_a)

		// Adversarial consistent stuck-black (0,0,0) flicker across 4,000 observations!
		// Tests whether non-broad mu_q16 adaptation actually thickens melt_bar (4->5->6->7)
		// and reduces false local melts compared to frozen a001 (which clamped at mu_q8=16, bar=4).
		rn := u64(0x7000_0000 + u64(pct * 997))
		for step in 0 ..< 4000 {
			// Concentrated on 64 active cells so cells get repeated visits (stressing consistent flicker!)
			cell := (step * 7) & 63
			obs := pic_a[cell]
			if (qk1.qk_rand(&rn) & 255) < noise_thr[ni] {
				obs = {0, 0, 0}
			}
			lk1.lk_observe_cell(c_a1, code, cell, obs)
			lk2.lk2_observe_cell(c_a2, code, cell, obs)
		}

		// Snapshot pre-edit noise resistance metrics strictly BEFORE running real 2x2 edit test!
		a1_mu_q8 := c_a1.mu_q16 >> 8
		a1_bar := lk1.lk_effective_melt_bar(c_a1)
		a1_false_local := c_a1.metrics.local_melts
		a1_false_whole := c_a1.metrics.whole_melts

		a2_mu_q8 := c_a2.mu_q16 >> 8
		a2_bar := lk2.lk2_effective_melt_bar(c_a2)
		a2_false_local := c_a2.metrics.local_melts
		a2_false_whole := c_a2.metrics.whole_melts

		// After noise adaptation, test BOTH a001 and a002 symmetrically on a real 2x2 edit (40 ticks/cell)!
		edit_welded_a1 := 0
		edit_welded_a2 := 0
		rn_edit := rn
		for _ in 0 ..< 40 {
			for dy in 0 ..< 2 {
				for dx in 0 ..< 2 {
					cell := qk1.cell_index(20 + dx, 20 + dy)
					obs := handle_rgb
					if (qk1.qk_rand(&rn_edit) & 255) < noise_thr[ni] {
						obs = {0, 0, 0}
					}
					if c_a1.sheet_phase == .CRYSTAL {
						lk1.lk_observe_cell(c_a1, code, cell, obs)
					}
					if c_a2.sheet_phase == .CRYSTAL {
						lk2.lk2_observe_cell(c_a2, code, cell, obs)
					}
				}
			}
		}
		for dy in 0 ..< 2 {
			for dx in 0 ..< 2 {
				cell := qk1.cell_index(20 + dx, 20 + dy)
				if c_a1.cell_phase[cell] == .GOLD_SEAM && c_a1.work_rgb[cell] == handle_rgb {
					edit_welded_a1 += 1
				}
				if c_a2.cell_phase[cell] == .GOLD_SEAM && c_a2.work_rgb[cell] == handle_rgb {
					edit_welded_a2 += 1
				}
			}
		}

		comma := "," if ni < len(noise_pcts) - 1 else ""
		fmt.sbprintf(
			&b,
			"    {{\"noise_pct\": %d, \"a001_mu_q8\": %d, \"a001_melt_bar\": %d, \"a001_false_local\": %d, \"a001_false_whole\": %d, \"a001_real_2x2_edit_welded\": %d, \"a002_mu_q8\": %d, \"a002_melt_bar\": %d, \"a002_false_local\": %d, \"a002_false_whole\": %d, \"a002_real_2x2_edit_welded\": %d}}%s\n",
			pct,
			a1_mu_q8, a1_bar, a1_false_local, a1_false_whole, edit_welded_a1,
			a2_mu_q8, a2_bar, a2_false_local, a2_false_whole, edit_welded_a2,
			comma,
		)
	}
	fmt.sbprintln(&b, "  ]")
	fmt.sbprintln(&b, "}")

	json_str := strings.to_string(b)
	if err := os.write_entire_file(out_path, transmute([]u8)json_str); err != nil {
		fmt.eprintln("FAILED to write results JSON:", err)
		os.exit(1)
	}
	fmt.println("LIQUITSUGI-A002 COMPLETE ->", out_path)
	fmt.printf("L2-1 Hot/Cold: a001=%d B -> a002_hot=%d B (%.2fx leaner) | LKJ2 disk=%d B vs dense=%d B (%.2fx smaller) | restore=%v (slots=%d) wokeABC=[%v,%v,%v]\n",
		size_of(lk1.Lk_Canvas), size_of(lk2.Lk2_Hot_Canvas), f64(size_of(lk1.Lk_Canvas)) / f64(size_of(lk2.Lk2_Hot_Canvas)),
		sparse_bytes, dense_equiv_bytes, f64(dense_equiv_bytes) / f64(sparse_bytes),
		ok_restore, slots_restored, rw_a && rw_a_ok, rw_b && rw_b_ok, rw_c && rw_c_ok)
	fmt.printf("L2-2 Lifecycle: wakeA=%d, wakeB=%d, wakeA'=%v (quar=%d, gold=%d, exact=%v, post_scribble=%v)\n",
		t_wake_a, t_wake_b, woke_ap, quar_on_wake, gold_ap, ap_exact, post_scribble_ok)
}
