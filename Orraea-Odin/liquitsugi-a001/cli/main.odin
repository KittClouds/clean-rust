package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import lk "../src"
import qk1 "../../quantsugi-a001/src"
import qk2 "../../quantsugi-a002/src"

// Scientific benchmark harness for LIQUITSUGI-A001 (L-KINTSUGI · Tile #100):
//   LK-1: Paint-vs.-Damage Paradox (transient glitches + physical RAM damage vs. persistent 4x4 gold-seam edit)
//   LK-2: Multi-Shape Lifecycle, Vernalis Shelter Wake & Quarantine (A -> B -> C -> A -> B -> A')
//   LK-3: Adaptive Viscosity Noise-Cliff Sweep (0%, 5%, 10%, 15%, 20%, 25% noise)
//   LK-4: Live PALADIN E_8(16) Shelter Latch Armor & Cold-Start Hash-Chained Journal Restore
//   LK-5: Shelter Exhaustion (9th world -> SHELTER_FULL, zero overwrite) & Memory/Speed Footprint

make_picture :: proc(seed: u64, out: ^qk1.Qk_Fano_Picture) {
	r := seed
	for i in 0 ..< lk.CELLS {
		z := qk1.qk_rand(&r)
		out[i] = {u8(z), u8(z >> 8), u8(z >> 16)}
	}
}

teach_world_to_crystal :: proc(c: ^lk.Lk_Canvas, code: ^qk1.Gf16_Code, target: ^qk1.Qk_Fano_Picture) -> (ticks_used: u64, woke: bool) {
	start_t := c.tick
	for pass in 0 ..< 8 {
		for i in 0 ..< lk.CELLS {
			_, ev := lk.lk_observe_cell(c, code, i, target[i])
			if ev == .VERNALIS_WAKE {
				woke = true
			}
			if c.sheet_phase == .CRYSTAL && c.work_rgb == target^ {
				return c.tick - start_t, woke
			}
		}
		_ = pass
	}
	return c.tick - start_t, woke
}

main :: proc() {
	out_path := "C:\\orraea-odin-target\\liquitsugi-a001\\liquitsugi-a001-results.json"
	if len(os.args) > 1 {
		out_path = os.args[1]
	}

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
	handle_rgb := [lk.COLOURS]u8{0xE8, 0xB8, 0x30}
	for dy in 0 ..< 4 {
		for dx in 0 ..< 4 {
			pic_a_edit[qk1.cell_index(10 + dx, 10 + dy)] = handle_rgb
		}
	}

	fmt.sbprintln(&b, "{")
	fmt.sbprintln(&b, `  "experiment": "liquitsugi-a001",`)
	fmt.sbprintln(&b, `  "tile_index": 100,`)
	fmt.sbprintln(&b, `  "grid": "32x32",`)
	fmt.sbprintf(&b, "  \"receipt_bytes\": %d,\n", size_of(lk.Lk_Receipt_64))
	fmt.sbprintf(&b, "  \"canvas_bytes\": %d,\n", size_of(lk.Lk_Canvas))
	fmt.sbprintln(&b, `  "authority": "proposed",`)
	fmt.sbprintln(&b, `  "qualification": "HOLD",`)

	// =========================================================================
	// LK-1: Paint-vs.-Damage Paradox
	// =========================================================================
	c1 := new(lk.Lk_Canvas)
	defer free(c1)
	lk.lk_canvas_init(c1)
	lk.lk_canvas_load_crystal(c1, code, pic_a)

	// 1a. 1,000 transient observation scratches (inconsistent colours) + confirmation ticks
	rng := u64(0x1001_CAFE_0001)
	for _ in 0 ..< 1000 {
		cell := int(qk1.qk_rand(&rng)) & (lk.CELLS - 1)
		z := qk1.qk_rand(&rng)
		g := [lk.COLOURS]u8{u8(z), u8(z >> 8), u8(z >> 16)}
		if g == pic_a[cell] { g[0] ~= 0x55 }
		lk.lk_observe_cell(c1, code, cell, g)
		ok_c := (cell + 29) & (lk.CELLS - 1)
		lk.lk_observe_cell(c1, code, ok_c, pic_a[ok_c])
		ok_c2 := (cell + 53) & (lk.CELLS - 1)
		lk.lk_observe_cell(c1, code, ok_c2, pic_a[ok_c2])
	}
	transient_local_melts := c1.metrics.local_melts
	transient_whole_melts := c1.metrics.whole_melts

	// 1b. Physical RAM damage battery on intact crystal (10x10 SCRIBBLE, 18x18 COLOURS_ONLY, 21x21 HOLE, id-delta)
	phys_passed := 0
	{
		r := u64(0x2001)
		qk1.qk_fano_hurt_rect(&c1.sheet, .SCRIBBLE, 4, 4, 10, 10, &r)
		e, _ := lk.lk_heal_physical_damage(c1, code, sched)
		if e == .WHOLE && c1.work_rgb == pic_a^ { phys_passed += 1 }
	}
	{
		r := u64(0x2002)
		qk1.qk_fano_hurt_rect(&c1.sheet, .COLOURS_ONLY, 3, 5, 18, 18, &r)
		e, _ := lk.lk_heal_physical_damage(c1, code, sched)
		if e == .WHOLE && c1.work_rgb == pic_a^ { phys_passed += 1 }
	}
	{
		r := u64(0x2003)
		qk1.qk_fano_hurt_rect(&c1.sheet, .HOLE, 2, 2, 21, 21, &r)
		e, _ := lk.lk_heal_physical_damage(c1, code, sched)
		if e == .WHOLE && c1.work_rgb == pic_a^ { phys_passed += 1 }
	}
	{
		qk1.qk_fano_hurt_identical_delta(&c1.sheet, 77, 1, 6, 0xC3)
		e, _ := lk.lk_heal_physical_damage(c1, code, sched)
		if e == .WHOLE && c1.work_rgb == pic_a^ { phys_passed += 1 }
	}

	// 1c. Persistent 4x4 handle edit (16 cells) -> surgical melt + GOLD_SEAM weld!
	t_edit := time.now()
	for _ in 0 ..< 10 {
		for dy in 0 ..< 4 {
			for dx in 0 ..< 4 {
				cell := qk1.cell_index(10 + dx, 10 + dy)
				lk.lk_observe_cell(c1, code, cell, handle_rgb)
			}
		}
	}
	edit_us := time.duration_microseconds(time.since(t_edit))
	crys1, liq1, gold1, quar1 := lk.lk_phase_counts(c1)
	edit_exact := (c1.work_rgb == pic_a_edit^)
	edit_sound := qk1.qk_fano_sound(code, &c1.sheet)
	ancestor_preserved := (c1.shelter_len == 1 && c1.shelter[0].rgb == pic_a^)

	// 1d. Post-edit 12x12 SCRIBBLE right over the newly welded 4x4 gold-seam handle ->
	//     must heal TO pic_a_edit (NOT erase back to pic_a)!
	r_post := u64(0x9999_1212)
	qk1.qk_fano_hurt_rect(&c1.sheet, .SCRIBBLE, 6, 6, 12, 12, &r_post)
	end_post, _ := lk.lk_heal_physical_damage(c1, code, sched)
	post_edit_healed_to_new := (end_post == .WHOLE && c1.work_rgb == pic_a_edit^)

	fmt.sbprintln(&b, `  "lk1_paint_vs_damage_paradox": {`)
	fmt.sbprintf(&b, "    \"transient_glitches\": 1000,\n")
	fmt.sbprintf(&b, "    \"transient_local_melts\": %d,\n", transient_local_melts)
	fmt.sbprintf(&b, "    \"transient_whole_melts\": %d,\n", transient_whole_melts)
	fmt.sbprintf(&b, "    \"physical_ram_damage_healed\": %d,\n", phys_passed)
	fmt.sbprintf(&b, "    \"physical_ram_damage_total\": 4,\n")
	fmt.sbprintf(&b, "    \"edit_patch_cells\": 16,\n")
	fmt.sbprintf(&b, "    \"post_edit_crystal_cells\": %d,\n", crys1)
	fmt.sbprintf(&b, "    \"post_edit_liquid_cells\": %d,\n", liq1)
	fmt.sbprintf(&b, "    \"post_edit_gold_seam_cells\": %d,\n", gold1)
	fmt.sbprintf(&b, "    \"post_edit_quarantined_cells\": %d,\n", quar1)
	fmt.sbprintf(&b, "    \"post_edit_whole_melts\": %d,\n", c1.metrics.whole_melts)
	fmt.sbprintf(&b, "    \"post_edit_exact_match\": %v,\n", edit_exact)
	fmt.sbprintf(&b, "    \"post_edit_mds_sound\": %v,\n", edit_sound)
	fmt.sbprintf(&b, "    \"ancestor_sheltered_intact\": %v,\n", ancestor_preserved)
	fmt.sbprintf(&b, "    \"post_edit_12x12_scribble_healed_to_new\": %v,\n", post_edit_healed_to_new)
	fmt.sbprintf(&b, "    \"edit_weld_us\": %d\n", i64(edit_us))
	fmt.sbprintln(&b, "  },")

	// =========================================================================
	// LK-2: Multi-Shape Lifecycle, Vernalis Wake & Quarantine (A -> B -> C -> A -> B -> A')
	// =========================================================================
	c2 := new(lk.Lk_Canvas)
	defer free(c2)
	lk.lk_canvas_init(c2)
	lk.lk_canvas_load_crystal(c2, code, pic_a)

	ticks_learn_b, woke_b_first := teach_world_to_crystal(c2, code, pic_b)
	b_exact := (c2.sheet_phase == .CRYSTAL && c2.work_rgb == pic_b^)

	ticks_learn_c, woke_c_first := teach_world_to_crystal(c2, code, pic_c)
	c_exact := (c2.sheet_phase == .CRYSTAL && c2.work_rgb == pic_c^)

	// Return to A -> must trigger VERNALIS_WAKE rapidly!
	ticks_wake_a, woke_a := teach_world_to_crystal(c2, code, pic_a)
	a_wake_exact := (c2.sheet_phase == .CRYSTAL && c2.work_rgb == pic_a^)

	// Return to B -> must trigger VERNALIS_WAKE rapidly!
	ticks_wake_b, woke_b := teach_world_to_crystal(c2, code, pic_b)
	b_wake_exact := (c2.sheet_phase == .CRYSTAL && c2.work_rgb == pic_b^)

	// Now switch from B -> A' (A with 4x4 handle at 10..13, 10..13)!
	// Observe stream of A' until whole-sheet melt + VERNALIS_WAKE of A (explicitly sampling
	// 2 handle cells during the 32-tick probe window so QUARANTINE on wake is genuinely exercised!),
	// then finish welding the 16-cell handle into GOLD_SEAM!
	t_ap_start := c2.tick
	woke_ap := false
	quar_after_wake := 0
	for step in 0 ..< 2048 {
		cell := (step * 17) & (lk.CELLS - 1) // strided scan across canvas
		if step == 36 { cell = qk1.cell_index(10, 10) }
		if step == 44 { cell = qk1.cell_index(11, 10) }
		_, ev := lk.lk_observe_cell(c2, code, cell, pic_a_edit[cell])
		if ev == .VERNALIS_WAKE {
			woke_ap = true
			_, _, _, quar_after_wake = lk.lk_phase_counts(c2)
			break
		}
	}
	// Finish confirming the 16 handle cells so they weld cleanly into GOLD_SEAM
	for _ in 0 ..< 10 {
		for dy in 0 ..< 4 {
			for dx in 0 ..< 4 {
				cell := qk1.cell_index(10 + dx, 10 + dy)
				lk.lk_observe_cell(c2, code, cell, pic_a_edit[cell])
			}
		}
	}
	ticks_ap_total := c2.tick - t_ap_start
	ap_exact := (c2.sheet_phase == .CRYSTAL && c2.work_rgb == pic_a_edit^)
	_, _, ap_gold, _ := lk.lk_phase_counts(c2)

	fmt.sbprintln(&b, `  "lk2_lifecycle_vernalis_and_quarantine": {`)
	fmt.sbprintf(&b, "    \"learn_b_ticks\": %d,\n", ticks_learn_b)
	fmt.sbprintf(&b, "    \"learn_b_woke\": %v,\n", woke_b_first)
	fmt.sbprintf(&b, "    \"learn_b_exact\": %v,\n", b_exact)
	fmt.sbprintf(&b, "    \"learn_c_ticks\": %d,\n", ticks_learn_c)
	fmt.sbprintf(&b, "    \"learn_c_woke\": %v,\n", woke_c_first)
	fmt.sbprintf(&b, "    \"learn_c_exact\": %v,\n", c_exact)
	fmt.sbprintf(&b, "    \"wake_a_ticks\": %d,\n", ticks_wake_a)
	fmt.sbprintf(&b, "    \"wake_a_triggered\": %v,\n", woke_a)
	fmt.sbprintf(&b, "    \"wake_a_exact\": %v,\n", a_wake_exact)
	fmt.sbprintf(&b, "    \"wake_b_ticks\": %d,\n", ticks_wake_b)
	fmt.sbprintf(&b, "    \"wake_b_triggered\": %v,\n", woke_b)
	fmt.sbprintf(&b, "    \"wake_b_exact\": %v,\n", b_wake_exact)
	fmt.sbprintf(&b, "    \"wake_a_prime_triggered\": %v,\n", woke_ap)
	fmt.sbprintf(&b, "    \"wake_a_prime_quarantined_on_wake\": %d,\n", quar_after_wake)
	fmt.sbprintf(&b, "    \"wake_a_prime_total_ticks\": %d,\n", ticks_ap_total)
	fmt.sbprintf(&b, "    \"wake_a_prime_exact\": %v,\n", ap_exact)
	fmt.sbprintf(&b, "    \"wake_a_prime_gold_seams\": %d,\n", ap_gold)
	fmt.sbprintf(&b, "    \"shelter_slots_used\": %d\n", c2.shelter_len)
	fmt.sbprintln(&b, "  },")

	// =========================================================================
	// LK-3: Adaptive Viscosity Noise-Cliff Sweep (0%, 5%, 10%, 15%, 20%, 25%)
	// =========================================================================
	noise_pcts := [6]int{0, 5, 10, 15, 20, 25}
	// Thresholds out of 256: 0, 13 (~5%), 26 (~10%), 38 (~15%), 51 (~20%), 64 (25%)
	noise_thr := [6]u64{0, 13, 26, 38, 51, 64}
	c3 := new(lk.Lk_Canvas)
	defer free(c3)

	fmt.sbprintln(&b, `  "lk3_viscosity_noise_sweep": [`)
	for pct, ni in noise_pcts {
		lk.lk_canvas_init(c3)
		lk.lk_canvas_load_crystal(c3, code, pic_a)
		rn := u64(0x3000_0000 + u64(pct * 777))
		// Phase A: 2,000 noisy observations of intact Picture A (measure false melts & mu adaptation!)
		for step in 0 ..< 2000 {
			cell := (step * 37) & (lk.CELLS - 1)
			obs := pic_a[cell]
			if (qk1.qk_rand(&rn) & 255) < noise_thr[ni] {
				z := qk1.qk_rand(&rn)
				obs = {u8(z), u8(z >> 8), u8(z >> 16)}
				if obs == pic_a[cell] { obs[0] ~= 0x33 }
			}
			lk.lk_observe_cell(c3, code, cell, obs)
		}
		false_local := c3.metrics.local_melts
		false_whole := c3.metrics.whole_melts
		mu_adapted := c3.mu_q16 >> 8
		bar_adapted := lk.lk_effective_melt_bar(c3)
		still_exact_a := (c3.sheet_phase == .CRYSTAL && c3.work_rgb == pic_a^)

		// Phase B: Under that SAME noise level, present a genuine persistent 2x2 edit (4 cells)
		// for 40 ticks/cell and test whether L-KINTSUGI still detects and welds the real edit!
		edit_welded := 0
		if still_exact_a {
			for _ in 0 ..< 40 {
				for dy in 0 ..< 2 {
					for dx in 0 ..< 2 {
						cell := qk1.cell_index(20 + dx, 20 + dy)
						obs := handle_rgb
						if (qk1.qk_rand(&rn) & 255) < noise_thr[ni] {
							z := qk1.qk_rand(&rn)
							obs = {u8(z), u8(z >> 8), u8(z >> 16)}
						}
						lk.lk_observe_cell(c3, code, cell, obs)
					}
				}
			}
			for dy in 0 ..< 2 {
				for dx in 0 ..< 2 {
					cell := qk1.cell_index(20 + dx, 20 + dy)
					if c3.cell_phase[cell] == .GOLD_SEAM && c3.work_rgb[cell] == handle_rgb {
						edit_welded += 1
					}
				}
			}
		}
		comma := "," if ni < len(noise_pcts) - 1 else ""
		fmt.sbprintf(
			&b,
			"    {{\"noise_pct\": %d, \"false_local_melts\": %d, \"false_whole_melts\": %d, \"adapted_mu_q8\": %d, \"adapted_melt_bar\": %d, \"intact_before_edit\": %v, \"real_2x2_edit_welded\": %d}}%s\n",
			pct, false_local, false_whole, mu_adapted, bar_adapted, still_exact_a, edit_welded, comma,
		)
	}
	fmt.sbprintln(&b, "  ],")

	// =========================================================================
	// LK-4: Live PALADIN E_8(16) Shelter Latch Armor & Cold-Start Journal Restore
	// =========================================================================
	// Use c2's real lifecycle latches & journal (contains A, B, C)!
	orig_latches := c2.latch
	// 4a. Clean check
	st_clean, _ := lk.lk_armor_latches(&c2.latch, c2.latch_held, &c2.metrics)
	// 4b. 1-lane & 2-lane disturbances within E_8(16) radius -> repaired!
	c2.latch[0] += 3
	st_rep1, _ := lk.lk_armor_latches(&c2.latch, c2.latch_held, &c2.metrics)
	rep1_exact := (c2.latch == orig_latches)
	c2.latch[0] -= 2
	c2.latch[1] += 3
	st_rep2, _ := lk.lk_armor_latches(&c2.latch, c2.latch_held, &c2.metrics)
	rep2_exact := (c2.latch == orig_latches)
	// 4c. Illegal lattice point displacement (+16, +16) -> must reject!
	c2.latch[0] += 16
	c2.latch[1] += 16
	st_rej, _ := lk.lk_armor_latches(&c2.latch, c2.latch_held, &c2.metrics)
	c2.latch = orig_latches

	// 4d. Cold-start restore from sealed hash-chained journal + tamper test + live Vernalis wake of A, B, C!
	restored := new(lk.Lk_Canvas)
	defer free(restored)
	ok_rest, slots_rest, dropped_rest := lk.lk_restore_from_journal(restored, c2.journal[:c2.journal_len])

	// Tamper 1 bit in receipt 0 -> must reject!
	saved_j0 := c2.journal[0]
	c2.journal[0].receipt.canvas_digest ~= 1
	tamper_chk := new(lk.Lk_Canvas)
	defer free(tamper_chk)
	ok_tamper, _, _ := lk.lk_restore_from_journal(tamper_chk, c2.journal[:c2.journal_len])
	c2.journal[0] = saved_j0

	// Live Vernalis wake of A, B, C from the cold-started restored canvas!
	_, rw_a := teach_world_to_crystal(restored, code, pic_a)
	rw_a_ok := (restored.work_rgb == pic_a^)
	_, rw_b := teach_world_to_crystal(restored, code, pic_b)
	rw_b_ok := (restored.work_rgb == pic_b^)
	_, rw_c := teach_world_to_crystal(restored, code, pic_c)
	rw_c_ok := (restored.work_rgb == pic_c^)

	fmt.sbprintln(&b, `  "lk4_e8_armor_and_cold_restore": {`)
	fmt.sbprintf(&b, "    \"e8_clean_status\": \"%v\",\n", st_clean)
	fmt.sbprintf(&b, "    \"e8_1lane_repaired\": %v,\n", st_rep1 == .LATTICE_REPAIRED && rep1_exact)
	fmt.sbprintf(&b, "    \"e8_2lane_repaired\": %v,\n", st_rep2 == .LATTICE_REPAIRED && rep2_exact)
	fmt.sbprintf(&b, "    \"e8_illegal_16_16_rejected\": %v,\n", st_rej == .LATTICE_REJECTED)
	fmt.sbprintf(&b, "    \"journal_entries\": %d,\n", c2.journal_len)
	fmt.sbprintf(&b, "    \"journal_root_hex\": \"%016x\",\n", c2.journal_root)
	fmt.sbprintf(&b, "    \"cold_restore_ok\": %v,\n", ok_rest)
	fmt.sbprintf(&b, "    \"cold_restore_slots\": %d,\n", slots_rest)
	fmt.sbprintf(&b, "    \"cold_restore_dropped\": %d,\n", dropped_rest)
	fmt.sbprintf(&b, "    \"tampered_journal_rejected\": %v,\n", !ok_tamper)
	fmt.sbprintf(&b, "    \"restored_woke_a_b_c\": [%v, %v, %v]\n", rw_a && rw_a_ok, rw_b && rw_b_ok, rw_c && rw_c_ok)
	fmt.sbprintln(&b, "  },")

	// =========================================================================
	// LK-5: Honest Shelter Exhaustion (9 distinct pictures > LK_SLOTS = 8)
	// =========================================================================
	c5 := new(lk.Lk_Canvas)
	defer free(c5)
	lk.lk_canvas_init(c5)
	worlds9 := new([9]qk1.Qk_Fano_Picture)
	defer free(worlds9)
	for w in 0 ..< 9 {
		make_picture(u64(0x5555_0000 + u64(w * 9991)), &worlds9[w])
	}
	lk.lk_canvas_load_crystal(c5, code, &worlds9[0])
	for w in 1 ..< 9 {
		teach_world_to_crystal(c5, code, &worlds9[w])
	}
	// Trigger one more melt on the 9th crystal -> shelter is full (8/8), must set SHELTER_FULL & preserve slots 0..7!
	flag_full_seen := false
	for i in 0 ..< 256 {
		_, ev := lk.lk_observe_cell(c5, code, i, worlds9[0][i])
		if (c5.last.flags & lk.LK_FLAG_SHELTER_FULL) != 0 {
			flag_full_seen = true
		}
		if ev == .MELTED_ABRUPT || ev == .MELTED_GRADUAL {
			break
		}
	}
	slots_0_7_intact := true
	for w in 0 ..< 8 {
		if c5.shelter[w].rgb != worlds9[w] {
			slots_0_7_intact = false
		}
	}

	fmt.sbprintln(&b, `  "lk5_shelter_exhaustion_cliff": {`)
	fmt.sbprintf(&b, "    \"max_slots\": %d,\n", lk.LK_SLOTS)
	fmt.sbprintf(&b, "    \"distinct_worlds_presented\": 9,\n")
	fmt.sbprintf(&b, "    \"shelter_len\": %d,\n", c5.shelter_len)
	fmt.sbprintf(&b, "    \"shelter_full_hits\": %d,\n", c5.metrics.shelter_full_hits)
	fmt.sbprintf(&b, "    \"shelter_full_flag_set\": %v,\n", flag_full_seen)
	fmt.sbprintf(&b, "    \"slots_0_to_7_never_overwritten\": %v\n", slots_0_7_intact)
	fmt.sbprintln(&b, "  }")
	fmt.sbprintln(&b, "}")

	json_str := strings.to_string(b)
	if err := os.write_entire_file(out_path, transmute([]u8)json_str); err != nil {
		fmt.eprintln("FAILED to write JSON:", out_path, err)
		os.exit(1)
	}
	fmt.println("LIQUITSUGI-A001 COMPLETE ->", out_path)
	fmt.printf("LK-1 Paradox: transient_melts=%d/%d | phys=%d/4 | gold_seams=%d (crystal=%d, whole_melts=%d) | post_scribble_to_new=%v\n",
		transient_local_melts, transient_whole_melts, phys_passed, gold1, crys1, c1.metrics.whole_melts, post_edit_healed_to_new)
	fmt.printf("LK-2 Lifecycle: learnB=%d, learnC=%d | wakeA=%d (%v), wakeB=%d (%v) | wakeA'=%v (quar=%d, gold=%d, exact=%v)\n",
		ticks_learn_b, ticks_learn_c, ticks_wake_a, woke_a, ticks_wake_b, woke_b, woke_ap, quar_after_wake, ap_gold, ap_exact)
	fmt.printf("LK-4 E8 & Restore: 1L=%v 2L=%v rej=%v | restore=%v (slots=%d) tamper_rej=%v | wokeABC=[%v,%v,%v]\n",
		st_rep1 == .LATTICE_REPAIRED && rep1_exact, st_rep2 == .LATTICE_REPAIRED && rep2_exact, st_rej == .LATTICE_REJECTED,
		ok_rest, slots_rest, !ok_tamper, rw_a && rw_a_ok, rw_b && rw_b_ok, rw_c && rw_c_ok)
	fmt.printf("LK-5 Exhaustion: slots=%d, full_hits=%d, flag=%v, slots_0_7_intact=%v\n",
		c5.shelter_len, c5.metrics.shelter_full_hits, flag_full_seen, slots_0_7_intact)
}
