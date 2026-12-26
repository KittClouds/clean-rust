package palindromia

// Collision logic with the BBM rule: particles are signals, rails are cells read at tick 6.

GATE_TICKS :: u32(6)

Gate_Result :: struct {
	a_not_b, not_a_b: bool, // the straight-through rails
	a_and_b:          bool, // both deflected rails
	clean:            bool, // nothing outside the named rails
	reversed:         bool, // running back gives the inputs exactly
	phase_slip_fails: bool, // running back on the wrong partition does not
}

// A enters at (4,4) heading down-right, B at (7,7) heading up-left.
bbm_gate :: proc "contextless" (a, b: bool) -> (g: Gate_Result) {
	start: Planes
	if a { start |= cell_mask(4, 4) }
	if b { start |= cell_mask(7, 7) }
	out := evolve_planes(.BBM, start, 0, GATE_TICKS)
	through_a, through_b := cell_mask(10, 10), cell_mask(1, 1)
	turned := cell_mask(1, 10) | cell_mask(10, 1)
	g.a_not_b = out & through_a == through_a
	g.not_a_b = out & through_b == through_b
	g.a_and_b = out & turned == turned
	g.clean = out & ~(through_a | through_b | turned) == {} && popcount(out) == popcount(start) && (g.a_and_b || out & turned == {})
	g.reversed = reverse_planes(.BBM, out, u64(GATE_TICKS), GATE_TICKS) == start
	g.phase_slip_fails = reverse_planes(.BBM, out, u64(GATE_TICKS) + 1, GATE_TICKS) != start
	return g
}

MIRROR_TICKS :: u32(7)

Mirror_Result :: struct {
	mirror_static:       bool, // the (even, odd) block alone never changes
	mirror_kept:         bool, // and is intact after being hit
	returned:            bool, // the particle is back at its start after 7 ticks...
	retraces:            bool, // ...having gone out and come back through the same cells
	even_block_unstable: bool, // the (even, even) block at (6..7, 6..7) falls apart
}

// A particle leaves (2,2) heading down-right and meets the 2x2 block at rows 6..7, columns 5..6.
bbm_mirror :: proc "contextless" () -> (m: Mirror_Result) {
	mirror := cell_mask(6, 5) | cell_mask(6, 6) | cell_mask(7, 5) | cell_mask(7, 6)
	m.mirror_static = evolve_planes(.BBM, mirror, 0, 1) == mirror && evolve_planes(.BBM, mirror, 1, 1) == mirror
	start := mirror | cell_mask(2, 2)
	m.mirror_kept, m.retraces = true, true
	for t in u32(0) ..= MIRROR_TICKS {
		now := evolve_planes(.BBM, start, 0, t)
		if now & mirror != mirror { m.mirror_kept = false }
		if now != evolve_planes(.BBM, start, 0, MIRROR_TICKS - t) { m.retraces = false }
	}
	far := evolve_planes(.BBM, start, 0, 3)
	m.returned = evolve_planes(.BBM, start, 0, MIRROR_TICKS) == start && far == mirror | cell_mask(5, 5)
	loose := cell_mask(6, 6) | cell_mask(6, 7) | cell_mask(7, 6) | cell_mask(7, 7)
	m.even_block_unstable = evolve_planes(.BBM, loose, 0, 2) != loose
	return m
}
