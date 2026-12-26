package liquitsugi

import "core:testing"
import qk1 "../../quantsugi-a001/src"
import qk2 "../../quantsugi-a002/src"

@(private)
make_test_picture :: proc "contextless" (seed: u64, out: ^qk1.Qk_Fano_Picture) {
	r := seed
	for i in 0 ..< CELLS {
		z := qk1.qk_rand(&r)
		out[i] = {u8(z), u8(z >> 8), u8(z >> 16)}
	}
}

@(test)
test_paradox_transient_damage_vs_persistent_gold_seam :: proc(t: ^testing.T) {
	code := new(qk1.Gf16_Code)
	defer free(code)
	qk1.gf16_code_init(code)

	sched := new(qk2.Fano_Chromatic_Schedule)
	defer free(sched)
	testing.expect(t, qk2.qk2_build_fano_chromatic_schedule(sched))

	pic_a := new(qk1.Qk_Fano_Picture)
	defer free(pic_a)
	make_test_picture(0xAAAA_0001, pic_a)

	canvas := new(Lk_Canvas)
	defer free(canvas)
	lk_canvas_init(canvas)
	lk_canvas_load_crystal(canvas, code, pic_a)
	testing.expect(t, qk1.qk_fano_sound(code, &canvas.sheet))

	// 1. Transient scratches (random inconsistent colours across 200 observations) -> 0 melts!
	rng := u64(0x1111_2222)
	for step in 0 ..< 200 {
		cell := int(qk1.qk_rand(&rng)) & (CELLS - 1)
		z := qk1.qk_rand(&rng)
		glitch := [COLOURS]u8{u8(z), u8(z >> 8), u8(z >> 16)}
		if glitch == pic_a[cell] { glitch[0] ~= 0x55 }
		lk_observe_cell(canvas, code, cell, glitch)
		// Followed by normal confirmation ticks
		ok_cell := (cell + 17) & (CELLS - 1)
		lk_observe_cell(canvas, code, ok_cell, pic_a[ok_cell])
		_ = step
	}
	testing.expect_value(t, canvas.metrics.local_melts, u32(0))
	testing.expect_value(t, canvas.metrics.whole_melts, u32(0))
	testing.expect(t, canvas.work_rgb == pic_a^)

	// 2. Persistent 4x4 handle edit (16 cells at x=10..13, y=10..13) -> surgical melt + GOLD_SEAM!
	pic_edited := new(qk1.Qk_Fano_Picture)
	defer free(pic_edited)
	pic_edited^ = pic_a^
	handle_rgb := [COLOURS]u8{0xE8, 0xB8, 0x30} // kintsugi gold!
	for dy in 0 ..< 4 {
		for dx in 0 ..< 4 {
			c := qk1.cell_index(10 + dx, 10 + dy)
			pic_edited[c] = handle_rgb
		}
	}
	// Stream 8 consistent observations per edited cell (4 to melt + 4 to refreeze into GOLD_SEAM)
	for _ in 0 ..< 8 {
		for dy in 0 ..< 4 {
			for dx in 0 ..< 4 {
				c := qk1.cell_index(10 + dx, 10 + dy)
				lk_observe_cell(canvas, code, c, handle_rgb)
			}
		}
	}

	crys, liq, gold, quar := lk_phase_counts(canvas)
	testing.expect_value(t, crys, CELLS - 16)
	testing.expect_value(t, liq, 0)
	testing.expect_value(t, gold, 16)
	testing.expect_value(t, quar, 0)
	testing.expect_value(t, canvas.metrics.whole_melts, u32(0))
	testing.expect(t, canvas.work_rgb == pic_edited^, "edited picture must match 1024/1024")
	testing.expect(t, qk1.qk_fano_sound(code, &canvas.sheet), "MDS notes must stay 100% sound after gold-seam weld")
	// Intact ancestor must be preserved in Shelter Slot 0!
	testing.expect_value(t, canvas.shelter_len, u8(1))
	testing.expect(t, canvas.shelter[0].rgb == pic_a^, "intact ancestor must be sheltered before first local melt")

	// 3. Inject 12x12 SCRIBBLE physical RAM damage right over the new gold-seamed handle ->
	//    must heal TO pic_edited (preserving the handle!), NOT back to pic_a!
	r_dmg := u64(0x9999_AAAA)
	qk1.qk_fano_hurt_rect(&canvas.sheet, .SCRIBBLE, 6, 6, 12, 12, &r_dmg)
	end_h, _ := lk_heal_physical_damage(canvas, code, sched)
	testing.expect_value(t, end_h, qk1.Q_Fano_End.WHOLE)
	testing.expect(t, canvas.work_rgb == pic_edited^, "RAM damage over gold seam must heal to the NEW edited picture")
}

@(test)
test_vernalis_wake_quarantine_and_e8_journal_restore :: proc(t: ^testing.T) {
	code := new(qk1.Gf16_Code)
	defer free(code)
	qk1.gf16_code_init(code)

	pic_a := new(qk1.Qk_Fano_Picture)
	pic_b := new(qk1.Qk_Fano_Picture)
	pic_a_prime := new(qk1.Qk_Fano_Picture)
	defer { free(pic_a); free(pic_b); free(pic_a_prime) }
	make_test_picture(0xAAAA_1001, pic_a)
	make_test_picture(0xBBBB_2002, pic_b)
	pic_a_prime^ = pic_a^
	for i in 0 ..< 4 {
		pic_a_prime[i] = {0xFA, 0xCE, u8(0x10 + i)}
	}

	canvas := new(Lk_Canvas)
	defer free(canvas)
	lk_canvas_init(canvas)
	lk_canvas_load_crystal(canvas, code, pic_a)

	// Switch world A -> B: present B observations until whole-sheet melt + re-crystallization of B!
	for pass in 0 ..< 6 {
		for i in 0 ..< CELLS {
			lk_observe_cell(canvas, code, i, pic_b[i])
		}
		if canvas.sheet_phase == .CRYSTAL && canvas.work_rgb == pic_b^ {
			break
		}
		_ = pass
	}
	testing.expect_value(t, canvas.sheet_phase, Lk_Sheet_Phase.CRYSTAL)
	testing.expect(t, canvas.work_rgb == pic_b^, "canvas must crystallize into world B")
	testing.expect_value(t, canvas.shelter_len, u8(1))
	testing.expect(t, canvas.shelter[0].rgb == pic_a^, "world A must be sheltered")

	// Switch world B -> A' (A with 4 mutated cells at 0..3):
	// First trigger whole-sheet melt from B, then verify VERNALIS_WAKE wakes A in 32 ticks
	// AND quarantines the contradicted cells 0..3 so they weld into GOLD_SEAM cleanly!
	woke := false
	for i in 0 ..< 512 {
		cell := i & (CELLS - 1)
		_, ev := lk_observe_cell(canvas, code, cell, pic_a_prime[cell])
		if ev == .VERNALIS_WAKE {
			woke = true
			break
		}
	}
	testing.expect(t, woke, "returning world A' must trigger VERNALIS_WAKE from shelter")
	testing.expect_value(t, canvas.sheet_phase, Lk_Sheet_Phase.CRYSTAL)
	// Confirm cells 0..3 weld into A' while rest of canvas is already A!
	for _ in 0 ..< 8 {
		for i in 0 ..< 4 {
			lk_observe_cell(canvas, code, i, pic_a_prime[i])
		}
	}
	testing.expect(t, canvas.work_rgb == pic_a_prime^, "waking A' must preserve new local mutation via quarantine + gold seam")

	// Live PALADIN E_8(16) latch armor check: perturb 2 latch lanes by +2 / -3 (within E_8 radius) -> repair!
	orig_latch := canvas.latch
	canvas.latch[0] += 2
	canvas.latch[1] -= 3
	st_rep, ev_rep := lk_armor_latches(&canvas.latch, canvas.latch_held, &canvas.metrics)
	testing.expect_value(t, st_rep, Lk_Status.LATTICE_REPAIRED)
	testing.expect_value(t, ev_rep, Lk_Event.LATTICE_REPAIRED)
	testing.expect(t, canvas.latch == orig_latch, "E_8(16) must restore exact latches")

	// Out-of-radius / illegal displacement (+16, +16) -> must fail closed LATTICE_REJECTED!
	canvas.latch[0] += 16
	canvas.latch[1] += 16
	st_rej, _ := lk_armor_latches(&canvas.latch, canvas.latch_held, &canvas.metrics)
	testing.expect_value(t, st_rej, Lk_Status.LATTICE_REJECTED)
	canvas.latch = orig_latch

	// Cold-start journal restore check (plus tamper detection!)
	restored := new(Lk_Canvas)
	defer free(restored)
	ok_r, slots_r, dropped_r := lk_restore_from_journal(restored, canvas.journal[:canvas.journal_len])
	testing.expect(t, ok_r, "valid sealed journal must restore cleanly")
	testing.expect(t, slots_r >= 2, "both A and B snapshots must restore into shelter bank")
	testing.expect_value(t, dropped_r, 0)

	// Tamper 1 bit in journal receipt -> must FAIL verification!
	bad_j := canvas.journal[0]
	canvas.journal[0].receipt.canvas_digest ~= 1
	ok_bad, _, _ := lk_restore_from_journal(restored, canvas.journal[:canvas.journal_len])
	canvas.journal[0] = bad_j
	testing.expect(t, !ok_bad, "tampered journal must be rejected")
}
