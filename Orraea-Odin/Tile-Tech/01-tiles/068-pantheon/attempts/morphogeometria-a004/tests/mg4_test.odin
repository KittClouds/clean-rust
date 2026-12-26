package pantheon_morphogeometria_a004_test

import "core:testing"
import mg4 "../src"

@(test)
test_10_geoms_and_8_faculties :: proc(t: ^testing.T) {
	gs := mg4.mg4_build_geoms(0x4001)
	testing.expect(t, gs[0].n_edges > 0 && gs[1].n_edges == 7 && gs[2].n_edges == 6 && gs[7].n_edges == 21, "matched N=7 graph invariants must hold")
	testing.expect(t, gs[7].diameter == 1 && gs[1].diameter == 3 && gs[3].diameter == 4, "diameters must match exact graph theory")

	for fi in 0 ..< mg4.MG4_NUM_FACS {
		c := mg4.mg4_eval_faculty(fi, &gs[0], 0x4001)
		testing.expect(t, c.score_pm >= 0 && c.score_pm <= 1000, "every faculty must produce bounded valid score")
	}
	// Verify NO universal Fano bias: TUBULINA_AXON prefers low-congestion RING/STAR over COMPLETE!
	t_ring := mg4.mg4_eval_faculty(6, &gs[1], 0x4001)
	t_comp := mg4.mg4_eval_faculty(6, &gs[7], 0x4001)
	testing.expect(t, t_ring.score_pm > t_comp.score_pm, "TUBULINA_AXON must prefer low-congestion Ring over Complete")
}
