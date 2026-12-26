package liquid_transducer

import "core:testing"
import chr "../../chronocyte/src"

@(private)
feed :: proc(c: ^Lst_Cell_640, rule: u64, addr: u8, flip := false) {
	bit := (rule >> addr) & 1 == 1
	lst_tick(c, addr, .ONE if bit != flip else .ZERO)
}

@(test)
test_decay_reaches_zero_and_conserves :: proc(t: ^testing.T) {
	a, ra, b, rb := i32(30), i32(32), i32(-30), i32(32)
	for _ in 0..<128 {
		a0, ra0 := a, ra
		a, ra = lst_decay(a, ra, 6)
		b, rb = lst_decay(b, rb, 6)
		testing.expect_value(t, (a << 6) + ra, (a0 << 6) + ra0 - a0)
	}
	testing.expect_value(t, a, 4)
	testing.expect_value(t, b, -4)
}

@(test)
test_counters_pack_every_value_without_touching_neighbours :: proc(t: ^testing.T) {
	c: [32]u8
	for i in u8(0)..<64 { lst_conf_set(&c, i, i32(i & 15) - 8) }
	for i in u8(0)..<64 { testing.expect_value(t, lst_conf_get(&c, i), i32(i & 15) - 8) }
}

@(test)
test_unknown_input_changes_nothing_but_the_clock :: proc(t: ^testing.T) {
	c: Lst_Cell_640
	lst_cell_init(&c)
	lst_latch_write(&c, 3, false)
	for i in u8(0)..<50 { feed(&c, 0x9669, i & 15) }
	for addr in 64..=255 {
		want := c
		out, status := lst_tick(&c, u8(addr), .ONE)
		testing.expect(t, out == 0 && status == .INPUT_HELD)
		want.clock.external_t += 1
		want.clock.rejected_t += 1
		want.last = c.last
		testing.expect_value(t, c, want)
	}
}

@(test)
test_no_label_means_no_learning :: proc(t: ^testing.T) {
	c: Lst_Cell_640
	lst_cell_init(&c)
	for i in u8(0)..<40 { feed(&c, 0x9669, i & 15) }
	lut, known, conf, errors := c.lut, c.known, c.conf, c.errors
	for i in u8(0)..<64 {
		_, status := lst_tick(&c, i, .NONE)
		testing.expect_value(t, status, Lst_Status.PREDICTED_ONLY)
	}
	testing.expect(t, c.lut == lut && c.known == known && c.conf == conf && c.errors == errors)
	testing.expect(t, c.last.flags == LST_FLAG_UNWITNESSED) // address 63 was never trained
}

@(test)
test_with_plasticity_off_a_crystal_is_never_written :: proc(t: ^testing.T) {
	c: Lst_Cell_640
	lst_cell_init(&c, .OFF)
	lst_load_crystal(&c, 0xE880, 0xFFFF)
	lut, known, conf, shelter := c.lut, c.known, c.conf, c.shelter
	for i in 0..<1000 {
		feed(&c, 0xE880, u8(i & 15), i & 15 == 5) // one label in 16 is wrong
		testing.expect_value(t, c.last.status, Lst_Status.CLEAN_CRYSTAL)
		testing.expect_value(t, c.last.probe_cost, 0)
	}
	testing.expect(t, c.lut == lut && c.known == known && c.conf == conf && c.shelter == shelter)
}

@(test)
test_three_errors_close_together_never_melt :: proc(t: ^testing.T) {
	for pattern in 0..<(1 << 12) {
		if chr.chr_pop64(u64(pattern)) > 3 { continue }
		c: Lst_Cell_640
		lst_cell_init(&c)
		lst_load_crystal(&c, 0x9669, 0xFFFF)
		for i in u32(0)..<12 { feed(&c, 0x9669, u8(i), (pattern >> i) & 1 == 1) }
		testing.expect_value(t, c.phase, Lst_Phase.CRYSTAL)
	}
	// four in a row do
	c: Lst_Cell_640
	lst_cell_init(&c)
	lst_load_crystal(&c, 0x9669, 0xFFFF)
	for i in u8(0)..<4 { feed(&c, 0x9669, i, true) }
	testing.expect_value(t, c.last.event, Lst_Event.MELTED_ABRUPT)
	testing.expect(t, c.shelter_len == 1 && c.shelter[0].lut == 0x9669)
}

@(test)
test_every_address_can_be_learned_and_compiled :: proc(t: ^testing.T) {
	rule := u64(0xD1B5_4A32_9C07_66E3)
	c: Lst_Cell_640
	lst_cell_init(&c)
	for i := 0; i < 4096 && c.phase != .CRYSTAL; i += 1 { feed(&c, rule, u8((i * 37) & 63)) }
	testing.expect_value(t, c.phase, Lst_Phase.CRYSTAL)
	testing.expect_value(t, c.lut, rule)
	testing.expect_value(t, c.known, max(u64))
	prog, ok := lst_compile_crystal(&c)
	testing.expect(t, ok)
	testing.expect_value(t, chr.chr_eval_pins6(&prog, chr.CHR_VAR_MASK), rule)
}

@(test)
test_weak_answers_are_not_frozen_as_facts :: proc(t: ^testing.T) {
	c: Lst_Cell_640
	lst_cell_init(&c)
	for i in 0..<60 { feed(&c, 0x9669, u8(i & 15)) }
	feed(&c, 0, 40, true) // one single label for address 40, and it is wrong
	waited := 0
	for i := 0; i < 1000 && c.phase != .CRYSTAL; i += 1 {
		feed(&c, 0x9669, u8(i & 15))
		waited = max(waited, int(c.freeze_wait))
	}
	testing.expect_value(t, c.phase, Lst_Phase.CRYSTAL)
	testing.expect_value(t, waited, LST_FREEZE_WAIT)
	testing.expect_value(t, c.known, 0xFFFF)
	lst_tick(&c, 40, .NONE)
	testing.expect_value(t, c.last.flags, LST_FLAG_UNWITNESSED)
}

@(test)
test_a_full_shelter_says_so_and_overwrites_nothing :: proc(t: ^testing.T) {
	c: Lst_Cell_640
	lst_cell_init(&c)
	for i in u64(0)..<8 { testing.expect(t, lst_shelter_add(&c, 0x101 * i, 0xFFFF, i)) }
	kept := c.shelter
	lst_load_crystal(&c, 0x9669, 0xFFFF)
	for i in u8(0)..<4 { feed(&c, 0x9669, i, true) }
	testing.expect_value(t, c.last.event, Lst_Event.MELTED_ABRUPT)
	testing.expect(t, c.last.flags & LST_FLAG_SHELTER_FULL != 0)
	testing.expect_value(t, c.shelter, kept)
	// a rule it already holds, or a wider version of one, still fits
	testing.expect(t, lst_shelter_add(&c, 0x101, 0xFFFF, 0))
	testing.expect(t, lst_shelter_add(&c, 0x101, 0xFF_FFFF, 0))
	testing.expect(t, c.shelter_len == 8 && c.shelter[1].known == 0xFF_FFFF)
}

@(test)
test_an_untrained_address_cannot_help_a_rule_wake :: proc(t: ^testing.T) {
	c: Lst_Cell_640
	lst_cell_init(&c)
	lst_shelter_add(&c, 0, 0x0001, 0) // knows only that address 0 gives 0
	c.probe_ticks = 0
	for i in u8(0)..<24 { feed(&c, 0, i & 15) }
	testing.expect(t, c.phase != .CRYSTAL)
}

@(test)
test_residual_is_rescaled_when_the_leak_changes :: proc(t: ^testing.T) {
	for part in i32(0)..<32 { // every lane at the same fraction of its own range
		c: Lst_Cell_640
		lst_cell_init(&c)
		c.phase = .CRYSTAL
		for i in 0..<8 { c.res_re[i], c.res_im[i] = i16(part << LST_LANE_K[i]), i16(part << LST_LANE_K[i]) }
		lst_set_phase(&c, .LIQUID)
		for i in 0..<8 { testing.expect(t, c.res_re[i] >= 0 && i32(c.res_re[i]) < i32(2) << LST_LANE_K[i]) }
		lst_liquid_step(&c, 0) // at rest, no input: everything must stay at rest
		testing.expect(t, c.re == {} && c.im == {})
	}
}

@(test)
test_no_lane_copies_another :: proc(t: ^testing.T) {
	c: Lst_Cell_640
	lst_cell_init(&c)
	for i in 0..<16 { lst_liquid_step(&c, 1 if i & 3 != 0 else -1) }
	for i in 0..<8 { for j in 0..<i { testing.expect(t, c.re[i] != c.re[j] || c.im[i] != c.im[j]) } }
}

@(test)
test_normal_error_rate_is_learned_not_drained :: proc(t: ^testing.T) {
	// 10% of answers wrong at random is a rate of 25.6 out of 256. The monitor alone, restarted when it raises an
	// alarm, since most crystals would melt before the estimate arrives. Average of 64 streams.
	total, seed := i32(0), u64(3)
	for _ in 0..<64 {
		c: Lst_Cell_640
		lst_cell_init(&c)
		for _ in 0..<4096 {
			seed = seed * 6364136223846793005 + 1442695040888963407
			if lst_watch(&c, ((seed >> 32) * 10) >> 32 == 0, true) != .NONE { c.fast, c.slow = 0, 0 }
		}
		total += c.mu_q16 >> 8
	}
	testing.expectf(t, total >= 64 * 22 && total <= 64 * 28, "sum of 64 estimates: %d", total)
}

@(test)
test_slow_alarm_catches_what_the_fast_one_cannot :: proc(t: ^testing.T) {
	c: Lst_Cell_640
	lst_cell_init(&c, .OFF)
	lst_load_crystal(&c, 0x9669, 0xFFFF)
	for i := 0; i < 512 && c.phase == .CRYSTAL; i += 1 {
		feed(&c, 0x9669, u8(i & 15), i & 7 == 7) // one error in 8, evenly spread
		testing.expect(t, c.last.cusum_fast <= 4)
	}
	testing.expect_value(t, c.last.event, Lst_Event.MELTED_GRADUAL)
}

@(test)
test_a_rule_that_returns_late_is_still_found :: proc(t: ^testing.T) {
	c: Lst_Cell_640
	lst_cell_init(&c)
	lst_shelter_add(&c, 0x9669, 0xFFFF, 0)
	c.probe_ticks = 0
	seed := u64(1)
	for i in 0..<60 { // labels with no rule in them, so nothing settles
		seed = seed * 6364136223846793005 + 1442695040888963407
		lst_tick(&c, u8(i & 15), .ONE if seed >> 63 == 1 else .ZERO)
	}
	testing.expect(t, c.phase == .LIQUID && c.probe_ticks == LST_PROBE_TICKS)
	woke := false
	for i := 0; i < 88 && !woke; i += 1 {
		// two rules alternate, so the rule cannot settle on its own before the next look
		feed(&c, 0x9669, u8(i & 15), i < 28 && i & 1 == 1)
		woke = c.last.event == .VERNALIS_WAKE
	}
	testing.expect(t, woke && c.lut == 0x9669)
}

@(test)
test_envelope_answers_only_when_it_is_clearly_better :: proc(t: ^testing.T) {
	// the label is the input five ticks ago, which is not in the address
	c: Lst_Cell_640
	lst_cell_init(&c)
	seed, past := u64(7), u64(0)
	spoke, right := 0, 0
	for _ in 0..<4096 {
		seed = seed * 6364136223846793005 + 1442695040888963407
		past = past << 1 | seed >> 63
		want := (past >> 5) & 1
		out, _ := lst_tick(&c, u8(past & 7), .ONE if want == 1 else .ZERO)
		if c.last.flags & LST_FLAG_ENVELOPE != 0 {
			spoke += 1
			right += int(u64(out) == want)
			testing.expect(t, c.phase != .CRYSTAL)
		}
	}
	testing.expectf(t, spoke > 2048 && right * 10 > spoke * 7, "answered %d times, %d right", spoke, right)

	// a rule the address does explain is left alone, and freezes as before
	lst_cell_init(&c)
	for i in 0..<512 {
		feed(&c, 0x9669, u8((i * 7) & 15))
		testing.expect(t, c.last.flags & LST_FLAG_ENVELOPE == 0)
	}
	testing.expect_value(t, c.phase, Lst_Phase.CRYSTAL)
}

@(test)
test_viscous_softens_when_the_rule_changes :: proc(t: ^testing.T) {
	c: Lst_Cell_640
	lst_cell_init(&c)
	for i := 0; i < 4096 && c.phase != .VISCOUS; i += 1 { feed(&c, 0x9669, u8(i & 15), i & 7 == 7) }
	testing.expect_value(t, c.phase, Lst_Phase.VISCOUS)
	softened := false
	for i := 0; i < 64 && !softened; i += 1 {
		feed(&c, ~u64(0x9669), u8(i & 15))
		softened = c.last.event == .SOFTENED
	}
	testing.expect(t, softened)
	testing.expect_value(t, c.shelter_len, 0) // it was never frozen, so there is nothing to keep
}

@(test)
test_armor_refuses_damage_that_lands_on_the_lattice :: proc(t: ^testing.T) {
	c: Lst_Cell_640
	lst_cell_init(&c)
	lst_latch_write(&c, 0, true)
	lst_latch_write(&c, 7, false)
	c.latch[0] += 11
	testing.expect_value(t, lst_armor_latches(&c), Lst_Status.LATTICE_REPAIRED)
	testing.expect(t, lst_latch_read(&c, 0) == 1 && c.latch[0] == 128)
	c.latch[0] += 16
	c.latch[1] += 16
	testing.expect_value(t, lst_armor_latches(&c), Lst_Status.LATTICE_REJECTED)
	testing.expect(t, c.latch[0] == 144 && c.latch[1] == 16)
	testing.expect_value(t, c.journal_len, 2)
	y, status := lst_armor({8, 8, 0, 0, 0, 0, 0, 0})
	testing.expect(t, status == .LATTICE_REJECTED && y == {8, 8, 0, 0, 0, 0, 0, 0})
}

@(test)
test_latch_lanes_are_checked :: proc(t: ^testing.T) {
	c: Lst_Cell_640
	lst_cell_init(&c)
	testing.expect(t, !lst_latch_write(&c, 8, true) && !lst_latch_clear(&c, 255))
	testing.expect_value(t, lst_latch_read(&c, 200), 0)
	lst_latch_write(&c, 2, false)
	testing.expect_value(t, lst_latch_read(&c, 2), -1)
	lst_latch_clear(&c, 2)
	testing.expect_value(t, lst_latch_read(&c, 2), 0)
}

@(test)
test_journal_refuses_reordering_and_blank_receipts :: proc(t: ^testing.T) {
	zero: Lst_Receipt_64
	lst_receipt_seal(&zero, 0)
	testing.expect(t, !lst_receipt_verify(zero, 0)) // status UNSET, even with a matching root
	c: Lst_Cell_640
	lst_cell_init(&c)
	lst_load_crystal(&c, 0x9669, 0xFFFF)
	c.latch[0] = 9
	lst_armor_latches(&c)
	first := c.last
	c.latch[0] = 40
	lst_armor_latches(&c)
	second := c.last
	testing.expect(t, lst_receipt_verify(first, 0) && lst_receipt_verify(second, first.origin_root))
	testing.expect(t, !lst_receipt_verify(second, 0) && !lst_receipt_verify(first, second.origin_root))
}

@(test)
test_unknown_tokens_do_not_age_the_protocol :: proc(t: ^testing.T) {
	p: Lst_Protocol
	lst_protocol_step(&p, 1)
	for _ in 0..<1000 { lst_protocol_step(&p, 0); lst_protocol_step(&p, 200) }
	lst_protocol_step(&p, 2)
	for _ in 0..<1000 { lst_protocol_step(&p, 0) }
	testing.expect(t, lst_protocol_step(&p, 3))
}

@(test)
test_one_changed_answer_melts_one_address :: proc(t: ^testing.T) {
	c: Lst_Cell_640
	lst_cell_init(&c)
	lst_load_crystal(&c, 0x9669, 0xFFFF)
	melts, freezes := 0, 0
	for i in 0..<16 * 12 {
		feed(&c, 0x9669 ~ 0x20, u8(i & 15)) // the answer at address 5 changed
		testing.expect(t, c.phase == .CRYSTAL)
		testing.expect_value(t, (c.lut ~ 0x9669) & ~u64(0x20), 0) // nothing else ever moves
		testing.expect_value(t, c.known | 0x20, 0xFFFF)
		melts += int(c.last.event == .LOCAL_MELT)
		freezes += int(c.last.event == .LOCAL_FROZEN)
		if melts == 1 && freezes == 0 { testing.expect_value(t, c.known, 0xFFDF) }
		if i == 16 * 4 + 5 { testing.expect(t, freezes == 0 && c.last.flags & LST_FLAG_UNWITNESSED != 0) } // one fresh label is not enough
	}
	testing.expect(t, melts == 1 && freezes == 1)
	testing.expect(t, c.lut == 0x9669 ~ 0x20 && c.known == 0xFFFF)
	testing.expect(t, c.shelter_len == 1 && c.shelter[0].lut == 0x9669 && c.shelter[0].known == 0xFFFF)
	testing.expect_value(t, c.active_shelter, 0)
}

@(test)
test_a_second_change_keeps_the_same_ancestor :: proc(t: ^testing.T) {
	c: Lst_Cell_640
	lst_cell_init(&c)
	lst_load_crystal(&c, 0x9669, 0xFFFF)
	for rule in ([3]u64{0x9669 ~ 0x20, 0x9669 ~ 0x60, 0x9669}) {
		for i in 0..<16 * 12 { feed(&c, rule, u8(i & 15)) }
		testing.expect(t, c.lut == rule && c.known == 0xFFFF && c.phase == .CRYSTAL)
	}
	testing.expect(t, c.shelter_len == 1 && c.shelter[0].lut == 0x9669)
}

@(test)
test_a_wrong_suspicion_heals :: proc(t: ^testing.T) {
	c: Lst_Cell_640
	lst_cell_init(&c)
	lst_load_crystal(&c, 0x9669, 0xFFFF)
	for i in 0..<16 * 14 { feed(&c, 0x9669, u8(i & 15), i & 15 == 5 && i < 64) } // four wrong labels in a row, then right ones
	testing.expect(t, c.lut == 0x9669 && c.known == 0xFFFF && c.phase == .CRYSTAL && c.shelter_len == 1)
}

@(test)
test_a_changed_rule_still_melts_whole :: proc(t: ^testing.T) {
	c: Lst_Cell_640
	lst_cell_init(&c)
	lst_load_crystal(&c, 0x9669, 0xFFFF)
	i := 0
	for ; i < 64 && c.phase == .CRYSTAL; i += 1 { feed(&c, 0xE880, u8(i & 15)) }
	testing.expect(t, c.phase == .LIQUID && i <= 32)
	testing.expect_value(t, c.quarantine, 0) // the rule is wrong, not a few addresses
}

@(test)
test_quarantine_outlives_a_melt_and_a_wake :: proc(t: ^testing.T) {
	for mode in ([2]Lst_Plasticity{.RELEARN, .SELECTIVE}) {
		c: Lst_Cell_640
		lst_cell_init(&c, mode)
		lst_load_crystal(&c, 0x9669, 0xFFFF)
		for _ in 0..<4 { feed(&c, 0x9669 ~ 0x20, 5) } // address 5 melts
		testing.expect_value(t, c.known, 0xFFDF)
		lst_melt(&c)
		testing.expect_value(t, c.quarantine, 0x20 if mode == .SELECTIVE else 0)
		for i := 6; c.phase != .CRYSTAL && i < 6 + 24; i += 1 { feed(&c, 0x9669 ~ 0x20, u8(i & 15)) } // sees address 5 once
		testing.expect_value(t, c.last.event, Lst_Event.VERNALIS_WAKE)
		// whole in one case, still in doubt at address 5 in the other
		testing.expect_value(t, c.known, 0xFFDF if mode == .SELECTIVE else 0xFFFF)
		testing.expect(t, c.shelter[0].lut == 0x9669 && c.quarantine == 0)
	}
}

@(test)
test_evidence_waits_for_a_rare_address :: proc(t: ^testing.T) {
	c: Lst_Cell_640
	lst_cell_init(&c)
	lst_load_crystal(&c, 0x9669, 0xFFFF)
	for seen in 1..=4 {
		for i in 0..<1000 { feed(&c, 0x9669, u8(i & 15) if i & 15 != 5 else 6) }
		feed(&c, 0x9669 ~ 0x20, 5)
		testing.expect_value(t, c.known, 0xFFFF if seen < 4 else 0xFFDF)
	}
}

@(test)
test_a_suspect_does_not_redefine_normal :: proc(t: ^testing.T) {
	c: Lst_Cell_640
	lst_cell_init(&c)
	lst_load_crystal(&c, 0x9669, 0xFFFF)
	feed(&c, 0x9669, 5, true)
	c.slow = 0 // let every tick count as calm, so that only the suspicion can hold the rate still
	rate := c.mu_q16
	for _ in 0..<2 {
		feed(&c, 0x9669, 5, true)
		testing.expect_value(t, c.mu_q16, rate)
		c.slow = 0
	}
	feed(&c, 0x9669, 6)
	testing.expect(t, c.mu_q16 < rate)
}

@(test)
test_an_untrained_address_is_learned_inside_a_crystal :: proc(t: ^testing.T) {
	c: Lst_Cell_640
	lst_cell_init(&c)
	lst_load_crystal(&c, 0x9669, 0xFFFF)
	for _ in 0..<4 {
		testing.expect(t, c.known == 0xFFFF)
		lst_tick(&c, 40, .ONE)
		testing.expect(t, c.phase == .CRYSTAL && c.fast == 0)
	}
	testing.expect(t, c.lut == 0x9669 | 1 << 40 && c.known == 0xFFFF | 1 << 40)
}

@(test)
test_a_full_shelter_is_flagged_by_a_local_melt :: proc(t: ^testing.T) {
	c: Lst_Cell_640
	lst_cell_init(&c)
	for i in u64(0)..<8 { lst_shelter_add(&c, 0x101 * i, 0xFFFF, i) }
	kept := c.shelter
	lst_load_crystal(&c, 0x9669, 0xFFFF)
	for _ in 0..<4 { feed(&c, 0x9669 ~ 0x20, 5) }
	testing.expect(t, c.last.event == .LOCAL_MELT && c.last.flags & LST_FLAG_SHELTER_FULL != 0)
	testing.expect(t, c.shelter == kept && c.active_shelter == LST_NO_SLOT)
}

@(test)
test_restore_brings_back_the_rule_and_its_changed_form :: proc(t: ^testing.T) {
	c: Lst_Cell_640
	lst_cell_init(&c)
	journal: [8]Lst_Receipt_64
	n := 0
	rule := u64(0x9669)
	for i in 0..<1024 {
		if i == 512 { rule ~= 0x20 }
		feed(&c, rule, u8((i * 7) & 15))
		if c.last.event != .NONE { journal[n], n = c.last, n + 1 }
	}
	testing.expect_value(t, n, 4) // thickened, crystallized, local melt, local freeze
	back: Lst_Cell_640
	testing.expect_value(t, lst_restore(&back, journal[:n]), 0)
	testing.expect(t, back.shelter_len == 2 && back.shelter[0].lut == 0x9669 && back.shelter[1].lut == 0x9669 ~ 0x20)
}

@(test)
test_right_labels_clear_suspicion :: proc(t: ^testing.T) {
	c: Lst_Cell_640
	lst_cell_init(&c)
	lst_load_crystal(&c, 0x9669, 0xFFFF)
	for i in 0..<64 { // wrong one time in four at address 5: sixteen errors in all, never four ahead
		feed(&c, 0x9669, 5, i & 3 == 3)
		testing.expect(t, c.known == 0xFFFF && c.phase == .CRYSTAL)
	}
}

@(test)
test_errors_at_two_addresses_do_not_melt_the_rule :: proc(t: ^testing.T) {
	c: Lst_Cell_640
	lst_cell_init(&c)
	lst_load_crystal(&c, 0x9669, 0xFFFF)
	for i in 0..<6 { // enough for the fast alarm
		feed(&c, 0x9669 ~ 0x60, u8(5 + (i & 1)))
		testing.expect(t, c.phase == .CRYSTAL && c.known == 0xFFFF)
	}
	testing.expect_value(t, c.fast, LST_FAST_ALARM - 1) // held ready: one more error elsewhere is judged at once
}

@(test)
test_a_wrong_rule_quarantines_nothing :: proc(t: ^testing.T) {
	c: Lst_Cell_640
	lst_cell_init(&c)
	lst_load_crystal(&c, 0x9669, 0xFFFF)
	for i in 0..<9 { // four addresses twice each, too slowly for the fast alarm, then one more
		feed(&c, 0x9669, u8(i & 3), true)
		if i < 8 {
			testing.expect_value(t, c.phase, Lst_Phase.CRYSTAL)
			for _ in 0..<2 { feed(&c, 0x9669, 9) }
		}
	}
	testing.expect(t, c.last.event == .MELTED_GRADUAL && c.quarantine == 0)
}
