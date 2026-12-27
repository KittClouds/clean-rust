package holonomia_a001_tests

import "core:testing"
import hol "../src"

@(test)
test_q8_group_axioms_exhaustive :: proc(t: ^testing.T) {
	// Exhaustive 8x8x8 = 512 associativity check + inverses + non-commutativity
	for a in u8(0) ..< 8 {
		testing.expect_value(t, hol.q8_mul(a, hol.q8_inv(a)), hol.Q8_P1)
		testing.expect_value(t, hol.q8_mul(hol.q8_inv(a), a), hol.Q8_P1)
		for b in u8(0) ..< 8 {
			for c in u8(0) ..< 8 {
				lhs := hol.q8_mul(hol.q8_mul(a, b), c)
				rhs := hol.q8_mul(a, hol.q8_mul(b, c))
				testing.expect_value(t, lhs, rhs)
			}
		}
	}
	testing.expect_value(t, hol.q8_mul(hol.Q8_PI, hol.Q8_PJ), hol.Q8_PK)
	testing.expect_value(t, hol.q8_mul(hol.Q8_PJ, hol.Q8_PI), hol.Q8_MK)
}

@(test)
test_z256_zero_key_camouflage_1000_ticks :: proc(t: ^testing.T) {
	g: hol.Gauge_Z256
	// Plant 16 secret bytes in interior plaquettes (r=4..19, c=10) with anti-fluxes parked at sink c=30
	secrets: [16]u8
	for i in 0 ..< 16 {
		secrets[i] = u8(0x11 * (i + 1) + 7)
		hol.z256_plant_flux(&g, 4 + i, 10, 30, secrets[i])
	}
	// Plant 2 global torus homology secrets (sx=0xA5, sy=0x5A)
	hol.z256_plant_torus_homology(&g, 0xA5, 0x5A)
	// Read reference torus cycles (row 0 has no Dirac strings; col 0 has no Dirac strings!)
	ref_tx := hol.z256_torus_cycle_x(&g, 0)
	ref_ty := hol.z256_torus_cycle_y(&g, 0)
	testing.expect_value(t, ref_tx, u8(0xA5))
	testing.expect_value(t, ref_ty, u8(0x5A))

	seed := u64(123456789)
	prev := g
	total_changed := 0
	for _ in 0 ..< 1000 {
		hol.z256_camouflage_tick(&g, &seed)
		total_changed += hol.z256_count_changed_edges(&prev, &g)
		prev = g
	}
	// > 99% of all 2,048 RAM bytes changed every single tick!
	testing.expect(t, total_changed > 1000 * 2020)
	// Yet 100% of secrets read back bit-exact with ZERO decryption key!
	for i in 0 ..< 16 {
		testing.expect_value(t, hol.z256_plaquette(&g, 4 + i, 10), secrets[i])
	}
	testing.expect_value(t, hol.z256_torus_cycle_x(&g, 0), u8(0xA5))
	testing.expect_value(t, hol.z256_torus_cycle_y(&g, 0), u8(0x5A))
}

@(test)
test_spanning_tree_zero_information_constructive :: proc(t: ^testing.T) {
	g: hol.Gauge_Z256
	secrets: [16]u8
	for i in 0 ..< 16 {
		secrets[i] = u8(0x33 + i * 13)
		hol.z256_plant_flux(&g, 4 + i, 10, 30, secrets[i])
	}
	hol.z256_plant_torus_homology(&g, 0x77, 0xCC)
	seed := u64(999888777)
	hol.z256_camouflage_tick(&g, &seed)

	// Constructively gauge-fix ALL 1,023 spanning-tree edges covering ALL 1,024 vertices to EXACT 0!
	zeroed := hol.z256_gauge_fix_spanning_tree_zero(&g)
	testing.expect_value(t, zeroed, 1023)

	// Every single stored secret remains 100% intact despite all 1,023 spanning-tree edges being identically 0!
	for i in 0 ..< 16 {
		testing.expect_value(t, hol.z256_plaquette(&g, 4 + i, 10), secrets[i])
	}
	testing.expect_value(t, hol.z256_torus_cycle_x(&g, 0), u8(0x77))
	testing.expect_value(t, hol.z256_torus_cycle_y(&g, 0), u8(0xCC))
}

@(test)
test_dead_crater_perimeter_stokes_readout :: proc(t: ^testing.T) {
	g: hol.Gauge_Z256
	// Plant 3 fluxes inside the 6x6 region [10, 16) x [10, 16) with sinks parked far away at c = 30
	hol.z256_plant_flux(&g, 11, 12, 30, 0x25)
	hol.z256_plant_flux(&g, 13, 14, 30, 0x41)
	hol.z256_plant_flux(&g, 14, 11, 30, 0x73)
	expected_sum := u8(0x25 + 0x41 + 0x73)

	seed := u64(555666)
	hol.z256_camouflage_tick(&g, &seed)
	// Completely DESTROY all 60 interior edges inside [10, 16) x [10, 16) with garbage 0xAA!
	wiped := hol.z256_wipe_crater_interior(&g, 10, 16, 10, 16, 0xAA)
	testing.expect_value(t, wiped, 60)

	// Walk ONLY the intact outer perimeter -> recovers EXACT trapped sum without entering the dead crater!
	got := hol.z256_perimeter_wilson_loop(&g, 10, 16, 10, 16)
	testing.expect_value(t, got, expected_sum)
}

@(test)
test_q8_nonabelian_conjugacy_and_route_proving :: proc(t: ^testing.T) {
	g: hol.Gauge_Q8
	// Plant Q8_PI (+i) flux at (12, 12) with anti-flux at (12, 28)
	hol.q8_plant_flux(&g, 12, 12, 28, hol.Q8_PI)
	seed := u64(424242)
	for _ in 0 ..< 16 { hol.q8_camouflage_tick(&g, &seed) }

	// Conjugacy class of plaquette (12, 12) stays {+i, -i} (class 2) under arbitrary Q_8 camouflage!
	w := hol.q8_plaquette(&g, 12, 12)
	testing.expect_value(t, hol.q8_conj_class(w), hol.q8_conj_class(hol.Q8_PI))

	// North vs South route from (12, 8) to (12, 16) enclosing flux (12, 12) detects the flux!
	hn, hs, hdiff := hol.q8_route_compare_north_south(&g, 12, 9, 15, 8, 16)
	testing.expect(t, hn != hs)
	testing.expect_value(t, hol.q8_conj_class(hdiff), hol.q8_conj_class(hol.Q8_PI))
}

@(test)
test_q8_nonabelian_two_flux_order_sensitivity :: proc(t: ^testing.T) {
	g: hol.Gauge_Q8
	// Plant +i flux at (10, 12) and +j flux at (14, 12) (sinks at c=28)
	hol.q8_plant_flux(&g, 10, 12, 28, hol.Q8_PI)
	hol.q8_plant_flux(&g, 14, 12, 28, hol.Q8_PJ)
	seed := u64(777888)
	for _ in 0 ..< 10 { hol.q8_camouflage_tick(&g, &seed) }

	// Loop A from basepoint (10, 10) encircles ONLY i-flux [10,11)x[10,14);
	// Loop B from basepoint (10, 10) goes down to encircle ONLY j-flux [14,15)x[10,14) and returns!
	// Even simpler: evaluate basepoint-shared loops at (10, 10) via rect loops shifted along col 10!
	loop_i := hol.q8_rect_wilson_loop(&g, 10, 12, 10, 14) // encloses (10,12) i-flux
	// Transport from (10,10) South to (14,10), circle j-flux [14,16)x[10,14), return North to (10,10)!
	d_dn := [4]u8{1, 1, 1, 1}
	t_dn, _, _ := hol.q8_transport_path(&g, 10, 10, d_dn[:])
	j_at_14 := hol.q8_rect_wilson_loop(&g, 14, 16, 10, 14)
	loop_j := hol.q8_mul(hol.q8_mul(t_dn, j_at_14), hol.q8_inv(t_dn))

	ij := hol.q8_mul(loop_i, loop_j)
	ji := hol.q8_mul(loop_j, loop_i)
	testing.expect(t, ij != ji)
	testing.expect_value(t, hol.q8_conj_class(ij), hol.q8_conj_class(hol.Q8_PK))
	testing.expect_value(t, hol.q8_conj_class(ji), hol.q8_conj_class(hol.Q8_PK))
	// Exact commutator loop_i * loop_j * inv(loop_i) * inv(loop_j) == -1 (central Q_8 commutator!)
	comm := hol.q8_mul(ij, hol.q8_inv(ji))
	testing.expect_value(t, comm, hol.Q8_M1)
}

@(test)
test_single_edge_forgery_curvature_localization :: proc(t: ^testing.T) {
	// Z_256 camouflaged flat grid + single vertical edge forgery vy[17][23] += 0x5E
	g: hol.Gauge_Z256
	exp: [hol.HOLO_N][hol.HOLO_N]u8
	seed := u64(31337)
	hol.z256_camouflage_tick(&g, &seed)
	g.vy[17][23] += 0x5E
	loc := hol.z256_localize_single_edge_forgery(&g, &exp)
	testing.expect(t, loc.found && loc.is_vert)
	testing.expect_value(t, loc.r, 17)
	testing.expect_value(t, loc.c, 23)
	testing.expect_value(t, loc.delta, u8(0x5E))

	// Q_8 camouflaged flat grid + single horizontal edge forgery hx[9][14] *= Q8_PJ
	gq: hol.Gauge_Q8
	hol.q8_camouflage_tick(&gq, &seed)
	gq.hx[9][14] = hol.q8_mul(gq.hx[9][14], hol.Q8_PJ)
	locq := hol.q8_localize_single_edge_forgery_flat(&gq)
	testing.expect(t, locq.found && !locq.is_vert)
	testing.expect_value(t, locq.r, 9)
	testing.expect_value(t, locq.c, 14)
}

@(test)
test_honest_torus_logical_string_blindness :: proc(t: ^testing.T) {
	// Flipping an entire 32-edge non-contractible torus string flips the torus secret with 0 local curvature!
	g: hol.Gauge_Z256
	exp: [hol.HOLO_N][hol.HOLO_N]u8
	seed := u64(8080)
	hol.z256_camouflage_tick(&g, &seed)
	hol.z256_plant_torus_homology(&g, 0x3C, 0)
	loc := hol.z256_localize_single_edge_forgery(&g, &exp)
	testing.expect_value(t, loc.nonzero_plaquettes, 0) // 100% locally invisible!
	testing.expect_value(t, hol.z256_torus_cycle_x(&g, 0), u8(0x3C))
}
