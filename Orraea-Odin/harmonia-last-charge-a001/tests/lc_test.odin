package lc_test

import ha "../../harmonia/src"
import hf "../../harmonia-friends-a001/src"
import lc "../src"
import "core:testing"

STEM_GENOME :: #load("../../blastema-a002/genomes/stem.txt", string)

@(test)
test_palindromia_fossil_zero_bit_rewind :: proc(t: ^testing.T) {
	f := hf.Idea{sorted = true, shape = {turn = 3, beat = 2}}
	for i in 0 ..< 16 { f.order[i] = u8((i * 5 + 3) % 16) }
	slot := lc.pal_fossil_store(&f, 32)
	testing.expect(t, slot.valid, "fossil slot must be valid")
	berr, ok := lc.pal_fossil_rewind_verify(&slot)
	testing.expect(t, ok, "Palindromia LIN2X2 rewind must succeed")
	testing.expect_value(t, berr, 0)
}

@(test)
test_holonomia_q8_camouflage_and_nonabelian :: proc(t: ^testing.T) {
	s1, s2: [lc.LISTEN]u64
	for i in 0 ..< lc.LISTEN { s1[i] = u64(i & 63); s2[i] = u64((i * 7) & 63) }
	camo_ok, h_ll, h_lk, is_dist, _, _ := lc.vibe_holonomia_audit(&s1, &s2, 6, 12345)
	testing.expect(t, camo_ok, "Q_8 conjugacy classes must survive 100% random vertex camouflage")
	testing.expect(t, is_dist, "j*i vs i*j must yield distinct non-Abelian holonomies (-k vs +k)")
	testing.expect(t, h_ll != h_lk, "commutator elements must differ")
}

@(test)
test_anyonica_fibonacci_braid_exact_unitarity :: proc(t: ^testing.T) {
	perm: [ha.WIRES]u8
	for i in 0 ..< 12 { perm[i] = u8(11 - i) }
	swaps, norm_ok, shake_ok, _, _, _ := lc.vibe_anyonica_braid(&perm, 12)
	testing.expect(t, swaps > 0, "reversal must produce swaps")
	testing.expect(t, norm_ok, "Fibonacci Z[zeta_10] G2 norm must equal Z10_ONE identically")
	testing.expect(t, shake_ok, "opposite braid shake pairs must cancel bit-for-bit")
}

@(test)
test_quad_kernel_fixed_point_inverts_crosstalk :: proc(t: ^testing.T) {
	w := 8
	all := ha.low_wires(w)
	exact := 0
	for x in u64(0) ..< 256 {
		// Apply exact bijective acyclic QUAD: y[i] = x[i] ^ (x[i-1] & x[i-2]) for i >= 2
		y := x
		for i in 2 ..< w {
			a := (x >> uint(i - 1)) & 1
			b := (x >> uint(i - 2)) & 1
			y ~= (a & b) << uint(i)
		}
		y &= all
		rec := lc.apply_quad_kernel(y, .AND_M1M2_FP, w)
		if rec == x { exact += 1 }
	}
	testing.expect_value(t, exact, 256)
}

@(test)
test_vascular_bus_quad_physics_invariants :: proc(t: ^testing.T) {
	tx := [5]u8{3, 3, 2, 3, 1}
	rel := [5]bool{true, true, true, true, false}

	// FLAT_CLAD: 0 delivered, 0 ledger error
	r_clad := lc.run_vascular_bus_battle(.CALM_BUS, .FLAT_CLAD, tx, rel, 200, 900, 1)
	testing.expect_value(t, r_clad.delivered, 0)
	testing.expect_value(t, r_clad.gel_ledger_err, i64(0))
	testing.expect_value(t, r_clad.council_right, 200)

	// CRATER_SIEGE: VEIN_AUTO cut down to 1 lane, CHIRALIA_EDGE & PRISM_VEIN_HYBRID survive with 0 backscatter!
	r_vein_cr := lc.run_vascular_bus_battle(.CRATER_SIEGE, .VEIN_AUTO, tx, rel, 200, 900, 2)
	r_chi_cr  := lc.run_vascular_bus_battle(.CRATER_SIEGE, .CHIRALIA_EDGE, tx, rel, 200, 900, 2)
	r_hyb_cr  := lc.run_vascular_bus_battle(.CRATER_SIEGE, .PRISM_VEIN_HYBRID, tx, rel, 200, 900, 2)
	testing.expect_value(t, r_vein_cr.gel_ledger_err, i64(0))
	testing.expect_value(t, r_chi_cr.delivered, 5)
	testing.expect_value(t, r_chi_cr.backscattered, 0)
	testing.expect_value(t, r_hyb_cr.gel_ledger_err, i64(0))
	testing.expect_value(t, r_hyb_cr.backscattered, 0)
	testing.expect_value(t, r_hyb_cr.elz_prob_ppm, u32(1_000_000))
	testing.expect(t, r_hyb_cr.delivered >= 4, "PRISM_VEIN_HYBRID must detour crater-cut lanes via Chiralia")
	testing.expect_value(t, r_hyb_cr.council_right, 900)

	// BOMB_BYZANTINE: SOFT_BUS detonates 2 bombs; PRISM_VEIN_HYBRID catches via Elitzur IFM!
	r_soft_bm := lc.run_vascular_bus_battle(.BOMB_BYZANTINE, .SOFT_BUS, tx, rel, 200, 900, 3)
	testing.expect_value(t, r_soft_bm.bombs_detonated, 2)
	testing.expect_value(t, r_soft_bm.council_right, 100)
}

@(test)
test_stem_genome_loads :: proc(t: ^testing.T) {
	st := new(lc.LC_State); defer free(st)
	lc.lc_state_init(st, STEM_GENOME)
	defer lc.lc_state_destroy(st)
	testing.expect(t, st.genome_ok, "blastema stem.txt must pass genome_valid")
}
