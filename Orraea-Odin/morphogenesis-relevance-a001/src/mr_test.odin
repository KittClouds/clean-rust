package morphogenesis_relevance_a001

import "core:testing"

@(test)
test_arena1_live_gel_codec_and_conservation :: proc(t: ^testing.T) {
	ops: u64 = 0
	a1 := run_arena1_gel_codec(&ops)

	testing.expect(t, a1.clad_rx == 0, "K=2 cladding must block transmission completely")
	testing.expect(t, a1.vein_codec_exact_ok, "Live 3-hop 16x16 gel must decode all 4 amplitudes accurately")
	testing.expect(t, a1.vein_xtalk_max == 0, "Adjacent lanes at sep=3 must have 0 crosstalk")
	testing.expect(t, a1.vein_scars == 0, "Stealth wave pulses <= 240 must leave 0 scars")
	testing.expect(t, a1.gel_max_ledger_err == 0 && a1.gel_neg_clamps == 0, "Exact 0-drift gel conservation failed")
	testing.expect(t, a1.slot_struct_bytes == 32, "Faculty_Slot must be exact 32 B (2-slot pool = 64 B)")
	testing.expect(t, a1.ok, "Arena 1 gate failed")
}

@(test)
test_full_morphogenesis_and_lacey_counterexamples :: proc(t: ^testing.T) {
	r1 := run_morphogenesis_relevance_a001()
	r2 := run_morphogenesis_relevance_a001()

	testing.expect(t, r1.origin_root == r2.origin_root, "Dual-run origin_root must be bit-identical")
	testing.expect(t, r1.total_ops == r2.total_ops, "Dual-run total_ops must be bit-identical")
	testing.expect(t, r1.arena2.beats_satisfice_trap, "MORPH_V2 must defeat Lacey Counterexample A (Satisficing Trap)")
	testing.expect(t, r1.arena2.beats_foreclosure_trap, "MORPH_V2 must defeat Lacey Counterexample B (Developmental Foreclosure)")
	testing.expect(t, r1.arena2.proves_real_exuvia, "MORPH_V2 must physically reclaim a slot in the fixed 2-slot 64 B pool on R3")
	testing.expect(t, r1.arena2.governed_beats_ungov, "Governed held-out verification must beat ungoverned dreamer and close B02 veins")
	testing.expect(t, r1.arena2.all_gel_err_zero, "Live 16x16 gel must have 0 conservation drift on all 21 episodes")
	testing.expect(t, r1.arena2.b02_and_null_ok, "Permanent B02 Wall and R6_NULL must hold across all 3 competitors")
	testing.expect(t, r1.arena3.ok, "Arena 3 must cleanly separate supervised >50% survival from unsupervised 50% cliff")
	testing.expect(t, r1.all_ok, "Full Morphogenesis of Relevance report must pass all gates")
}
