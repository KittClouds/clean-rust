package mahoraga_mimesis_a001

import "core:testing"

@(test)
test_obfuscated_bent_semantic_equivalence :: proc(t: ^testing.T) {
	cs1, cs5: Curse_State
	b1 := curse_make_box(&cs1, .C1_BENT_6W, 1)
	b5 := curse_make_box(&cs5, .C5_BENT_OBFUSCATED, 1)
	for x := u64(0); x < 64; x += 1 {
		y1 := b1.step(b1.inside, x)
		y5 := b5.step(b5.inside, x)
		testing.expect_value(t, y1, y5)
	}
}

@(test)
test_mahoraga_mimesis_wheel_full :: proc(t: ^testing.T) {
	rep := run_mahoraga_mimesis_a001()
	testing.expect(t, rep.m2_beats_m0_det, "M2 must beat M0 Mahoraga-only on out-of-family curses")
	testing.expect(t, rep.m2_zero_revisit_pokes, "M2 must recall returning curses with 0 Mimesis pokes")
	testing.expect(t, rep.m2_dedup_clone_ok, "M2 must recognize obfuscated clone via canonical spoke and face")
	testing.expect(t, rep.m2_noise_refused_ok, "M2 must refuse white-noise hallucination and save pokes vs M1")
	testing.expect(t, rep.m2_stoch_boundary_ok, "M2 must honestly flag stochastic noise boundary")
	testing.expect(t, rep.m2_cbwa_sealed_ok, "M2 CBWA v2.5 SHA-256 crystal seal must verify")
	free_all(context.temp_allocator)
}
