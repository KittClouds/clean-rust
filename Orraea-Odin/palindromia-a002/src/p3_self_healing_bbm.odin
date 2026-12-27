package palindromia_a002

// Palindromia V3 Module 3: Self-Healing Reversible 32x32 BBM Logic Computer!
// Combines pal_logic.odin's reversible billiard-ball collision gates with V3's 32x32 engine
// and 12 B/tick spacetime breadcrumbs:
//   - Runs 4 parallel independent BBM reversible logic gates simultaneously on 32x32 (one per 16x16 quadrant!),
//     computing 4x (A & ~B, ~A & B, A & B) = 12 reversible logic rails in parallel over T = 6 ticks!
//   - When a mid-flight 1-bit OR 2-bit cosmic ray strikes ANY cell at ANY unknown tick t* in [1, T-1]:
//     detects corruption via 12 B/tick breadcrumbs, rewinds to t*, surgically deletes the cosmic ray,
//     re-evolves cleanly to tick T, and verifies 100% exact logic truth tables + exact tick-0 reversibility!
// Zero floats, zero heap, zero division, zero `do`.

BBM_QUAD_TICKS :: u32(6)

BBM_Quad_Outputs :: struct {
	a_not_b:  [4]bool,
	not_a_b:  [4]bool,
	a_and_b:  [4]bool,
	clean:    bool,
	reversed: bool,
}

// Fixed 8-cell input port geometry of the 4-gate BBM circuit (independent of input bit values a, b).
bbm_quad_input_mask :: proc "contextless" () -> (mask: Planes32) {
	q_off := [4][2]int{{0, 0}, {0, 16}, {16, 0}, {16, 16}}
	for q in 0 ..< 4 {
		qr, qc := q_off[q][0], q_off[q][1]
		mask = planes32_or(mask, cell_mask32(qr + 4, qc + 4))
		mask = planes32_or(mask, cell_mask32(qr + 7, qc + 7))
	}
	return mask
}

// Build initial 32x32 state for 4 parallel BBM reversible collision gates (one per 16x16 quadrant!).
// Quadrant q has origin (qr, qc) in {(0,0), (0,16), (16,0), (16,16)}:
//   Input A_q enters at (qr+4, qc+4) heading down-right; Input B_q enters at (qr+7, qc+7) heading up-left.
bbm_quad_init :: proc "contextless" (a, b: [4]bool) -> (start: Planes32) {
	q_off := [4][2]int{{0, 0}, {0, 16}, {16, 0}, {16, 16}}
	for q in 0 ..< 4 {
		qr, qc := q_off[q][0], q_off[q][1]
		if a[q] { start = planes32_or(start, cell_mask32(qr + 4, qc + 4)) }
		if b[q] { start = planes32_or(start, cell_mask32(qr + 7, qc + 7)) }
	}
	return start
}

// Read all 4 parallel BBM gates' output rails at tick 6 and check cleanliness + exact reversibility!
bbm_quad_read :: proc "contextless" (out_state, expected_start: Planes32) -> (res: BBM_Quad_Outputs) {
	q_off := [4][2]int{{0, 0}, {0, 16}, {16, 0}, {16, 16}}
	all_rails: Planes32
	res.clean = true
	for q in 0 ..< 4 {
		qr, qc := q_off[q][0], q_off[q][1]
		ta := cell_mask32(qr + 10, qc + 10)
		tb := cell_mask32(qr + 1, qc + 1)
		tn := planes32_or(cell_mask32(qr + 1, qc + 10), cell_mask32(qr + 10, qc + 1))
		all_rails = planes32_or(all_rails, planes32_or(ta, planes32_or(tb, tn)))

		res.a_not_b[q] = (planes32_and(out_state, ta) == ta)
		res.not_a_b[q] = (planes32_and(out_state, tb) == tb)
		res.a_and_b[q] = (planes32_and(out_state, tn) == tn)
		if !res.a_and_b[q] && popcount32(planes32_and(out_state, tn)) != 0 {
			res.clean = false
		}
	}
	if popcount32(planes32_andnot(out_state, all_rails)) != 0 {
		res.clean = false
	}
	if popcount32(out_state) != popcount32(expected_start) {
		res.clean = false
	}
	rev := reverse_planes32(.BBM, out_state, u64(BBM_QUAD_TICKS), BBM_QUAD_TICKS)
	res.reversed = (rev == expected_start)
	return res
}

SelfHeal_BBM_Result :: struct {
	surgery:       Surgery32_Result,
	raw_outputs:   BBM_Quad_Outputs, // BEFORE self-healing (corrupted by mid-flight cosmic ray!)
	healed_outputs: BBM_Quad_Outputs, // AFTER spacetime surgery!
	logic_exact:   bool,
}

// Execute the 4-gate parallel reversible BBM computer under a mid-flight 1-bit or 2-bit cosmic ray,
// detect via 12 B/tick breadcrumbs, surgically rewind & repair, and verify exact 12-rail logic + reversibility!
bbm_quad_run_under_cosmic_ray :: proc "contextless" (
	a, b:      [4]bool,
	fault_t:   u32,
	fault_cnt: int, // 1 or 2
	fr, fc:    [2]int,
) -> (res: SelfHeal_BBM_Result) {
	start := bbm_quad_init(a, b)
	// Record 12 B/tick breadcrumbs along clean execution (only 7 * 12 = 84 B total!)
	trace: [BBM_QUAD_TICKS + 1]Breadcrumb12_32
	_ = evolve32_with_breadcrumbs(start, .BBM, false, {}, BBM_QUAD_TICKS, trace[:])

	// Simulate live run where cosmic ray hits at tick `fault_t` in [0, BBM_QUAD_TICKS]!
	st := evolve_planes32(.BBM, start, 0, fault_t)
	st = flip_cell32(st, fr[0], fc[0])
	if fault_cnt >= 2 {
		st = flip_cell32(st, fr[1], fc[1])
	}
	corrupted_end := evolve_planes32(.BBM, st, u64(fault_t), BBM_QUAD_TICKS - fault_t)
	res.raw_outputs = bbm_quad_read(corrupted_end, start)

	// Self-heal using ONLY `corrupted_end` + the 84-byte breadcrumb trace + fixed 8-cell circuit input port mask
	// (zero input values, zero full state snapshots; breaks (16,16) antipodal diagonal aliasing on 32x32 torus!)
	res.surgery = spacetime_surgery32(corrupted_end, .BBM, false, {}, BBM_QUAD_TICKS, trace[:], true, bbm_quad_input_mask())
	if res.surgery.status == .REPAIRED_1BIT || res.surgery.status == .REPAIRED_2BIT || res.surgery.status == .NO_FAULT_CLEAN {
		res.healed_outputs = bbm_quad_read(res.surgery.final_clean, start)
		ok := res.healed_outputs.clean && res.healed_outputs.reversed
		for q in 0 ..< 4 {
			if res.healed_outputs.a_not_b[q] != (a[q] && !b[q]) { ok = false }
			if res.healed_outputs.not_a_b[q] != (!a[q] && b[q]) { ok = false }
			if res.healed_outputs.a_and_b[q] != (a[q] && b[q])  { ok = false }
		}
		res.logic_exact = ok
	}
	return res
}
