package holonomia_a001

// HOLONOMIA-A001 Module 4: Dead-Crater Destruction, Camouflage Uniformity Audit & Frame Sync.
// Provides:
//   - `z256_wipe_crater_interior`: completely zeroes/destroys EVERY interior edge strictly inside
//     rectangle [r0, r1) x [c0, c1) while leaving the intact outer perimeter untouched — proving
//     Discrete Stokes' Theorem reads the exact total flux of a destroyed zone without entering it!
//   - `z256_count_changed_edges`: measures what fraction of the 2,048 physical RAM bytes mutate
//     across a single zero-key gauge camouflage tick (expected ~255/256 = 99.6%).
//   - `q8_route_compare_north_south`: transports a packet from (r_mid, cL) to (r_mid, cR) via a
//     North path vs South path enclosing a flux at (r_mid, c_mid) and returns the exact holonomy
//     difference `H_N * inv(H_S)` (conjugacy-class invariant, proving which side of the flux it passed!).
// Zero floats, zero heap allocations, zero `do`.

// Destroy ALL interior edges strictly inside box [r0, r1) x [c0, c1) (keeps the 4 perimeter walls intact!).
// Interior horizontal edges: rows r in (r0+1 ..< r1), cols c in (c0 ..< c1).
// Interior vertical edges:   rows r in (r0 ..< r1),   cols c in (c0+1 ..< c1).
z256_wipe_crater_interior :: proc "contextless" (g: ^Gauge_Z256, r0, r1, c0, c1: int, fill_val: u8 = 0) -> (wiped_edges: int) {
	for r := r0 + 1; r < r1; r += 1 {
		for c in c0 ..< c1 {
			g.hx[r & HOLO_MASK][c & HOLO_MASK] = fill_val
			wiped_edges += 1
		}
	}
	for r in r0 ..< r1 {
		for c := c0 + 1; c < c1; c += 1 {
			g.vy[r & HOLO_MASK][c & HOLO_MASK] = fill_val
			wiped_edges += 1
		}
	}
	return wiped_edges
}

z256_count_changed_edges :: proc "contextless" (a, b: ^Gauge_Z256) -> (changed: int) {
	for r in 0 ..< HOLO_N {
		for c in 0 ..< HOLO_N {
			if a.hx[r][c] != b.hx[r][c] { changed += 1 }
			if a.vy[r][c] != b.vy[r][c] { changed += 1 }
		}
	}
	return changed
}

// Compare parallel transport from A=(r_mid, c0) to B=(r_mid, c1) via:
//   North path: N to r_top, E from c0..c1, S back to r_mid
//   South path: S to r_bot, E from c0..c1, N back to r_mid
// Returns H_north, H_south, and their closed-loop route-difference holonomy H_diff = H_north * inv(H_south)!
q8_route_compare_north_south :: proc "contextless" (
	g:           ^Gauge_Q8,
	r_mid:       int,
	r_top, r_bot: int,
	c0, c1:      int,
) -> (h_north, h_south, h_diff: u8) {
	// North route: (r_mid, c0) -> N -> (r_top, c0) -> E -> (r_top, c1) -> S -> (r_mid, c1)
	hn := Q8_P1
	r, c := r_mid, c0
	for r > r_top {
		lnk, nr, nc := q8_step_link(g, r, c, 3) // N
		hn = q8_mul(hn, lnk)
		r, c = nr, nc
	}
	for c < c1 {
		lnk, nr, nc := q8_step_link(g, r, c, 0) // E
		hn = q8_mul(hn, lnk)
		r, c = nr, nc
	}
	for r < r_mid {
		lnk, nr, nc := q8_step_link(g, r, c, 1) // S
		hn = q8_mul(hn, lnk)
		r, c = nr, nc
	}

	// South route: (r_mid, c0) -> S -> (r_bot, c0) -> E -> (r_bot, c1) -> N -> (r_mid, c1)
	hs := Q8_P1
	r, c = r_mid, c0
	for r < r_bot {
		lnk, nr, nc := q8_step_link(g, r, c, 1) // S
		hs = q8_mul(hs, lnk)
		r, c = nr, nc
	}
	for c < c1 {
		lnk, nr, nc := q8_step_link(g, r, c, 0) // E
		hs = q8_mul(hs, lnk)
		r, c = nr, nc
	}
	for r > r_mid {
		lnk, nr, nc := q8_step_link(g, r, c, 3) // N
		hs = q8_mul(hs, lnk)
		r, c = nr, nc
	}
	return hn, hs, q8_mul(hn, q8_inv(hs))
}
