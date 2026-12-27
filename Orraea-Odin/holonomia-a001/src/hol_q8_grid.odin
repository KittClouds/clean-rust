package holonomia_a001

// HOLONOMIA-A001 Module 3: 32x32 Non-Abelian Quaternion (Q_8) Lattice Gauge Engine.
// Implements exact non-Abelian gauge physics on a 32x32 torus:
//   - Vertex gauge transform: U_{u->v} <- g[u] * U_{u->v} * g[v]^{-1}
//   - Plaquette Wilson loop: W_sq(r, c) = hx[r][c] * vy[r][c+1] * inv(hx[r+1][c]) * inv(vy[r][c])
//   - Gauge invariance of conjugacy classes: W' = g * W * g^{-1} -> conj_class(W') == conj_class(W) EXACTLY!
//   - Route-Proving Parallel Transport: walking North vs South around a Q_8 flux yields distinct
//     parallel-transported frames (holonomy difference = non-trivial Q_8 rotation!), AND circling
//     two non-commuting fluxes (i-flux then j-flux vs j-flux then i-flux) yields +k vs -k!
//   - Single-edge forgery localization from non-identity 2x2 curvature plaquettes.
// Zero floats, zero heap allocations, zero `do`.

Gauge_Q8 :: struct {
	hx: [HOLO_N][HOLO_N]u8, // values in 0..7 (Q_8), 0 = +1 identity!
	vy: [HOLO_N][HOLO_N]u8,
}
#assert(size_of(Gauge_Q8) == 2048)

Vertex_Q8 :: [HOLO_N][HOLO_N]u8

// Plant isolated Q_8 flux `f` at plaquette (pr, pc) with anti-flux inv(f) at (pr, sink_c)
// on an initially flat or disjoint-row Q_8 grid via horizontal Dirac string vy[pr][c] *= f.
q8_plant_flux :: proc "contextless" (g: ^Gauge_Q8, pr, pc, sink_c: int, flux: u8) {
	r := pr & HOLO_MASK
	c := (pc + 1) & HOLO_MASK
	end_c := sink_c & HOLO_MASK
	for steps := 0; steps < HOLO_N; steps += 1 {
		g.vy[r][c] = q8_mul(g.vy[r][c], flux)
		if c == end_c { break }
		c = (c + 1) & HOLO_MASK
	}
}

q8_apply_vertex_gauge :: proc "contextless" (g: ^Gauge_Q8, v: ^Vertex_Q8) {
	for r in 0 ..< HOLO_N {
		rn := (r + 1) & HOLO_MASK
		for c in 0 ..< HOLO_N {
			cn := (c + 1) & HOLO_MASK
			g.hx[r][c] = q8_mul(q8_mul(v[r][c], g.hx[r][c]), q8_inv(v[r][cn]))
			g.vy[r][c] = q8_mul(q8_mul(v[r][c], g.vy[r][c]), q8_inv(v[rn][c]))
		}
	}
}

q8_camouflage_tick :: proc "contextless" (g: ^Gauge_Q8, seed: ^u64) {
	v: Vertex_Q8
	for r in 0 ..< HOLO_N {
		for c in 0 ..< HOLO_N {
			v[r][c] = u8(holo_rng_next(seed) & 7)
		}
	}
	q8_apply_vertex_gauge(g, &v)
}

// CW Plaquette Wilson loop starting at top-left vertex (r, c).
q8_plaquette :: #force_inline proc "contextless" (g: ^Gauge_Q8, r, c: int) -> u8 {
	rr := r & HOLO_MASK
	cc := c & HOLO_MASK
	rn := (rr + 1) & HOLO_MASK
	cn := (cc + 1) & HOLO_MASK
	u := q8_mul(g.hx[rr][cc], g.vy[rr][cn])
	u = q8_mul(u, q8_inv(g.hx[rn][cc]))
	return q8_mul(u, q8_inv(g.vy[rr][cc]))
}

// Parallel transport along a single step: dir in {0=E, 1=S, 2=W, 3=N}.
q8_step_link :: #force_inline proc "contextless" (g: ^Gauge_Q8, r, c, dir: int) -> (link: u8, nr, nc: int) {
	rr := r & HOLO_MASK
	cc := c & HOLO_MASK
	switch dir {
	case 0: // East
		return g.hx[rr][cc], rr, (cc + 1) & HOLO_MASK
	case 1: // South
		return g.vy[rr][cc], (rr + 1) & HOLO_MASK, cc
	case 2: // West (inverse East)
		pc := (cc - 1) & HOLO_MASK
		return q8_inv(g.hx[rr][pc]), rr, pc
	case:   // North (inverse South)
		pr := (rr - 1) & HOLO_MASK
		return q8_inv(g.vy[pr][cc]), pr, cc
	}
}

// Parallel-transport along a sequence of cardinal steps (0=E, 1=S, 2=W, 3=N) starting at (r0, c0).
q8_transport_path :: proc "contextless" (g: ^Gauge_Q8, r0, c0: int, dirs: []u8) -> (hol: u8, er, ec: int) {
	hol = Q8_P1
	r, c := r0 & HOLO_MASK, c0 & HOLO_MASK
	for d in dirs {
		lnk, nr, nc := q8_step_link(g, r, c, int(d))
		hol = q8_mul(hol, lnk)
		r, c = nr, nc
	}
	return hol, r, c
}

// CW rectangular Wilson loop based at (r0, c0) around [r0, r1) x [c0, c1).
q8_rect_wilson_loop :: proc "contextless" (g: ^Gauge_Q8, r0, r1, c0, c1: int) -> u8 {
	hol := Q8_P1
	for c in c0 ..< c1 { hol = q8_mul(hol, g.hx[r0 & HOLO_MASK][c & HOLO_MASK]) }
	for r in r0 ..< r1 { hol = q8_mul(hol, g.vy[r & HOLO_MASK][c1 & HOLO_MASK]) }
	for c := c1 - 1; c >= c0; c -= 1 { hol = q8_mul(hol, q8_inv(g.hx[r1 & HOLO_MASK][c & HOLO_MASK])) }
	for r := r1 - 1; r >= r0; r -= 1 { hol = q8_mul(hol, q8_inv(g.vy[r & HOLO_MASK][c0 & HOLO_MASK])) }
	return hol
}

// Localize any single-edge forgery on a flat Q_8 gauge grid purely from 2x2 non-identity plaquette curvature!
q8_localize_single_edge_forgery_flat :: proc "contextless" (g: ^Gauge_Q8) -> (loc: Forgery_Loc) {
	nz_r, nz_c: [4]int
	cnt := 0
	for r in 0 ..< HOLO_N {
		for c in 0 ..< HOLO_N {
			if q8_plaquette(g, r, c) != Q8_P1 {
				if cnt < 4 {
					nz_r[cnt] = r
					nz_c[cnt] = c
				}
				cnt += 1
			}
		}
	}
	loc.nonzero_plaquettes = cnt
	if cnt != 2 { return loc }
	r0, c0 := nz_r[0], nz_c[0]
	r1, c1 := nz_r[1], nz_c[1]
	if c0 == c1 {
		if ((r0 + 1) & HOLO_MASK) == r1 { loc.found = true; loc.is_vert = false; loc.r = r1; loc.c = c0; return loc }
		if ((r1 + 1) & HOLO_MASK) == r0 { loc.found = true; loc.is_vert = false; loc.r = r0; loc.c = c0; return loc }
	}
	if r0 == r1 {
		if ((c0 + 1) & HOLO_MASK) == c1 { loc.found = true; loc.is_vert = true; loc.r = r0; loc.c = c1; return loc }
		if ((c1 + 1) & HOLO_MASK) == c0 { loc.found = true; loc.is_vert = true; loc.r = r0; loc.c = c0; return loc }
	}
	return loc
}
