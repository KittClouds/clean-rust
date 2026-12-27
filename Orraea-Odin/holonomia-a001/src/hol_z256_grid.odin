package holonomia_a001

// HOLONOMIA-A001 Module 2: 32x32 Abelian Z_256 Discrete Lattice Gauge Memory.
// Memory lives strictly in gauge-invariant closed-loop holonomies (plaquettes & torus homology cycles),
// NOT in raw edge/cell values:
//   - `hx[r][c]` = directed East edge  (r, c) -> (r, (c+1)&31)
//   - `vy[r][c]` = directed South edge (r, c) -> ((r+1)&31, c)
//   - Vertex gauge transformation: U_{u->v} <- g[u] + U_{u->v} - g[v] (mod 256)
//   - Plaquette curvature: W_sq(r, c) = hx[r][c] + vy[r][c+1] - hx[r+1][c] - vy[r][c] (mod 256)
//   - Spanning-tree gauge fixing: sets ALL 1,023 edges of a full spanning tree to 0 identically,
//     proving constructively that any spanning tree leaks 0 bits of stored secrets!
//   - Perimeter-only Wilson loop: reads the exact total flux trapped inside an unreachable/wiped crater!
//   - Local curvature forgery localizer: pinpoints any single poisoned edge from 2x2 plaquette syndromes!
// Zero floats, zero heap allocations, zero `do`.

Gauge_Z256 :: struct {
	hx: [HOLO_N][HOLO_N]u8, // East links  (1,024 B)
	vy: [HOLO_N][HOLO_N]u8, // South links (1,024 B)
}
#assert(size_of(Gauge_Z256) == 2048)

Vertex_Z256 :: [HOLO_N][HOLO_N]u8

// Plant localized flux +flux at plaquette (pr, pc) with compensating anti-flux -flux parked at (pr, sink_c)
// via a horizontal Dirac string of vertical links vy[pr][c] for c = (pc+1) .. sink_c (wrapping mod 32).
z256_plant_flux :: proc "contextless" (g: ^Gauge_Z256, pr, pc, sink_c: int, flux: u8) {
	r := pr & HOLO_MASK
	c := (pc + 1) & HOLO_MASK
	end_c := sink_c & HOLO_MASK
	for steps := 0; steps < HOLO_N; steps += 1 {
		g.vy[r][c] = z256_mul(g.vy[r][c], flux)
		if c == end_c { break }
		c = (c + 1) & HOLO_MASK
	}
}

// Plant global zero-curvature torus homology secrets (sx, sy): leaves EVERY 2x2 plaquette 100% FLAT (0)!
z256_plant_torus_homology :: proc "contextless" (g: ^Gauge_Z256, sx, sy: u8) {
	for r in 0 ..< HOLO_N {
		g.hx[r][0] = z256_mul(g.hx[r][0], sx)
	}
	for c in 0 ..< HOLO_N {
		g.vy[0][c] = z256_mul(g.vy[0][c], sy)
	}
}

// Apply an arbitrary local vertex gauge transformation (zero-key camouflage!).
z256_apply_vertex_gauge :: proc "contextless" (g: ^Gauge_Z256, v: ^Vertex_Z256) {
	for r in 0 ..< HOLO_N {
		rn := (r + 1) & HOLO_MASK
		for c in 0 ..< HOLO_N {
			cn := (c + 1) & HOLO_MASK
			g.hx[r][c] = v[r][c] + g.hx[r][c] - v[r][cn]
			g.vy[r][c] = v[r][c] + g.vy[r][c] - v[rn][c]
		}
	}
}

// Apply one full-grid random camouflage tick (1,024 fresh random vertex gauges!).
z256_camouflage_tick :: proc "contextless" (g: ^Gauge_Z256, seed: ^u64) {
	v: Vertex_Z256
	for r in 0 ..< HOLO_N {
		for c in 0 ..< HOLO_N {
			v[r][c] = u8(holo_rng_next(seed) >> 56)
		}
	}
	z256_apply_vertex_gauge(g, &v)
}

// Single 2x2 plaquette Wilson loop (CW from top-left (r, c)): strictly gauge-invariant!
z256_plaquette :: #force_inline proc "contextless" (g: ^Gauge_Z256, r, c: int) -> u8 {
	rr := r & HOLO_MASK
	cc := c & HOLO_MASK
	rn := (rr + 1) & HOLO_MASK
	cn := (cc + 1) & HOLO_MASK
	return g.hx[rr][cc] + g.vy[rr][cn] - g.hx[rn][cc] - g.vy[rr][cc]
}

// Global non-contractible torus cycles (horizontal along row r, vertical along col c): strictly gauge-invariant!
z256_torus_cycle_x :: proc "contextless" (g: ^Gauge_Z256, row: int) -> u8 {
	r := row & HOLO_MASK
	acc: u8 = 0
	for c in 0 ..< HOLO_N { acc += g.hx[r][c] }
	return acc
}

z256_torus_cycle_y :: proc "contextless" (g: ^Gauge_Z256, col: int) -> u8 {
	c := col & HOLO_MASK
	acc: u8 = 0
	for r in 0 ..< HOLO_N { acc += g.vy[r][c] }
	return acc
}

// Discrete Stokes' Theorem: walk ONLY the outer perimeter of rectangle [r0, r1) x [c0, c1) (r1 > r0, c1 > c0,
// non-wrapping interior box) without touching a single interior edge!
// Returns the exact sum of all plaquette fluxes inside [r0, r1) x [c0, c1) mod 256!
z256_perimeter_wilson_loop :: proc "contextless" (g: ^Gauge_Z256, r0, r1, c0, c1: int) -> u8 {
	acc: u8 = 0
	// Top edge: East from (r0, c0) -> (r0, c1)
	for c in c0 ..< c1 { acc += g.hx[r0 & HOLO_MASK][c & HOLO_MASK] }
	// Right edge: South from (r0, c1) -> (r1, c1)
	for r in r0 ..< r1 { acc += g.vy[r & HOLO_MASK][c1 & HOLO_MASK] }
	// Bottom edge: West (reverse East) from (r1, c1) -> (r1, c0)
	for c in c0 ..< c1 { acc -= g.hx[r1 & HOLO_MASK][c & HOLO_MASK] }
	// Left edge: North (reverse South) from (r1, c0) -> (r0, c0)
	for r in r0 ..< r1 { acc -= g.vy[r & HOLO_MASK][c0 & HOLO_MASK] }
	return acc
}

// Constructive Spanning-Tree Zero-Information Witness!
// Uses the comb spanning tree covering ALL 1,024 vertices (1,023 edges):
//   - Column 0 vertical spine: vy[r][0] for r = 0..30 (31 edges)
//   - Every row horizontal comb: hx[r][c] for r = 0..31, c = 0..30 (992 edges)
// Computes exact vertex gauge v[r][c] so that AFTER applying z256_apply_vertex_gauge(g, &v),
// EVERY SINGLE ONE of those 1,023 spanning-tree edges becomes EXACTLY 0 — proving that stealing
// all 1,023 tree edges reveals literally 0 bits of any stored secret!
z256_gauge_fix_spanning_tree_zero :: proc "contextless" (g: ^Gauge_Z256) -> (zeroed_tree_edges: int) {
	v: Vertex_Z256
	v[0][0] = 0
	// Set v[r+1][0] = v[r][0] + vy[r][0] so vy'[r][0] = v[r][0] + vy[r][0] - v[r+1][0] == 0!
	for r in 0 ..< HOLO_N - 1 {
		v[r + 1][0] = v[r][0] + g.vy[r][0]
	}
	// Set v[r][c+1] = v[r][c] + hx[r][c] so hx'[r][c] = v[r][c] + hx[r][c] - v[r][c+1] == 0!
	for r in 0 ..< HOLO_N {
		for c in 0 ..< HOLO_N - 1 {
			v[r][c + 1] = v[r][c] + g.hx[r][c]
		}
	}
	z256_apply_vertex_gauge(g, &v)

	for r in 0 ..< HOLO_N - 1 {
		if g.vy[r][0] == 0 { zeroed_tree_edges += 1 }
	}
	for r in 0 ..< HOLO_N {
		for c in 0 ..< HOLO_N - 1 {
			if g.hx[r][c] == 0 { zeroed_tree_edges += 1 }
		}
	}
	return zeroed_tree_edges
}

// Localize a single-edge forgery from residual curvature synd[r][c] = W_actual(r,c) - W_expected(r,c) (mod 256).
// A single corrupted horizontal edge hx[r][c] (+delta) lights up (r, c) with +delta and (r-1, c) with -delta!
// A single corrupted vertical edge   vy[r][c] (+delta) lights up (r, c-1) with +delta and (r, c) with -delta!
Forgery_Loc :: struct {
	found:    bool,
	is_vert:  bool, // false = hx[r][c], true = vy[r][c]
	r:        int,
	c:        int,
	delta:    u8,
	nonzero_plaquettes: int,
}

z256_localize_single_edge_forgery :: proc "contextless" (g: ^Gauge_Z256, expected_flux: ^[HOLO_N][HOLO_N]u8) -> (loc: Forgery_Loc) {
	nz_r, nz_c: [4]int
	nz_val: [4]u8
	cnt := 0
	for r in 0 ..< HOLO_N {
		for c in 0 ..< HOLO_N {
			d := z256_plaquette(g, r, c) - expected_flux[r][c]
			if d != 0 {
				if cnt < 4 {
					nz_r[cnt] = r
					nz_c[cnt] = c
					nz_val[cnt] = d
				}
				cnt += 1
			}
		}
	}
	loc.nonzero_plaquettes = cnt
	if cnt != 2 { return loc }
	if u8(nz_val[0] + nz_val[1]) != 0 { return loc }

	r0, c0, d0 := nz_r[0], nz_c[0], nz_val[0]
	r1, c1, d1 := nz_r[1], nz_c[1], nz_val[1]
	// Case A: same column, adjacent rows -> horizontal edge hx[r_bottom][c0]!
	if c0 == c1 {
		if ((r0 + 1) & HOLO_MASK) == r1 {
			// r0 is top (r-1), r1 is bottom (r) -> delta is d1 (since plaq(r,c) gets +delta, plaq(r-1,c) gets -delta)
			loc.found = true; loc.is_vert = false; loc.r = r1; loc.c = c0; loc.delta = d1
			return loc
		}
		if ((r1 + 1) & HOLO_MASK) == r0 {
			loc.found = true; loc.is_vert = false; loc.r = r0; loc.c = c0; loc.delta = d0
			return loc
		}
	}
	// Case B: same row, adjacent columns -> vertical edge vy[r0][c_right]!
	if r0 == r1 {
		if ((c0 + 1) & HOLO_MASK) == c1 {
			// c0 is left (c-1, gets +delta), c1 is right (c, gets -delta)
			loc.found = true; loc.is_vert = true; loc.r = r0; loc.c = c1; loc.delta = d0
			return loc
		}
		if ((c1 + 1) & HOLO_MASK) == c0 {
			loc.found = true; loc.is_vert = true; loc.r = r0; loc.c = c0; loc.delta = d1
			return loc
		}
	}
	return loc
}
