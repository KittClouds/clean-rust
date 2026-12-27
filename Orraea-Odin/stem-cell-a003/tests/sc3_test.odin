package stem_cell_a003_tests

import "core:testing"
import sc3 "../src"

@(test)
test_stem_cell_a003_all_gates :: proc(t: ^testing.T) {
	rep := new(sc3.Sc3_Report); defer free(rep)
	p1 := new(sc3.Gmn_Clone_Pool); defer free(p1)
	p2 := new(sc3.Gmn_Clone_Pool); defer free(p2)

	sc3.run_stem_cell_a003_suite(rep, p1, p2)

	// SC3-G0: Exact cloned GMN energy conservation & zero leaks
	testing.expect(t, rep.g0_all_lerr_zero, "Cloned GMN ledger error, clamps, eval scars, and wave leaks must all be 0")

	// SC3-G1: Developmental interference in A0_OPEN at N=4 & N=8, solved by acquired selective membranes A3_SELECT!
	testing.expect(t, rep.conj_interference_confirmed, "A0_OPEN must fail N=4 and N=8 under sample-by-sample development")
	testing.expect(t, rep.conj_acquired_scales_n4_n8, "A3_ACQ_SELECT must hit 4/4 and 8/8 with fewer walls than A1_PREDEF")

	// SC3-G2: Identical epithelium control (even OR x 4 fails in A0_OPEN and succeeds via acquired membranes!)
	testing.expect(t, rep.g2_ident_4[0].exact < 4 && rep.g2_ident_4[3].exact == 4, "SC3-G2 identical epithelium polar membrane discovery")

	// SC3-G3: ONLY A3_ACQ_SELECT solves cooperative multicellular XOR across the acquired membrane!
	testing.expect(t, rep.conj_selective_beats_walls, "ONLY A3_ACQ_SELECT must hit 4/4 cooperative C2_XOR while A0, A1, A2 all fail")

	// SC3-G4: Frozen pure evaluation holds 4/4 (16/16) with 0 eval scars
	testing.expect(t, rep.g4_frozen_pure_exact == 4 && rep.g4_frozen_pure_hits == 16, "SC3-G4 frozen pure evaluation")

	// SC3-G5: Causal membrane ablation & transplantation
	testing.expect(t, rep.g5_baseline_exact == 4 && rep.g5_full_transp_exact == 4, "SC3-G5 baseline & full transplant")
	testing.expect(t, rep.g5_dissolve_mem_exact < 4 && rep.g5_mem_only_exact < 4, "SC3-G5 both dissolving membrane AND stripping interior K break specialization")

	// SC3-G6: Single-cell online XOR negative control vs multicellular online XOR (4/4) & HC comparator (4/4)
	testing.expect(t, rep.g6_online_1cell_xor < 4 && rep.g6_hc_1cell_xor == 4 && rep.g6_online_coop_xor == 4, "SC3-G6 online vs HC vs multicellular XOR")
}
