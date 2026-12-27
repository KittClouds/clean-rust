package morphogenesis_relevance_a002

import "core:testing"

@(test)
test_arena1_dioscuri_compression_and_gel :: proc(t: ^testing.T) {
	ops: u64 = 0
	a1 := run_arena1_dioscuri_and_gel(&ops)

	testing.expect(t, a1.clad_rx == 0 && a1.vein_codec_exact_ok && a1.gel_max_ledger_err == 0, "Live 16x16 gel codec failed")
	testing.expect(t, a1.d1_canon_count < a1.d1_raw_count, "Dioscuri depth-1 compression must prune equivalent expressions")
	testing.expect(t, a1.d2_canon_3var_count < a1.d2_raw_3var_count, "Dioscuri u128 depth-2 compression must prune equivalent expressions")
	testing.expect(t, a1.mem.active_pool_bytes == 64 && a1.mem.fossil_bytes == 16, "Active pool must be 64 B and fossil archive 16 B")
	testing.expect(t, a1.mem.total_org_bytes > a1.mem.active_pool_bytes, "Honest total memory ledger must include dream court and gel")
	testing.expect(t, a1.ok, "Arena 1 gate failed")
}

@(test)
test_morphogenesis_a002_all_four_arenas :: proc(t: ^testing.T) {
	r1 := run_morphogenesis_relevance_a002()
	r2 := run_morphogenesis_relevance_a002()

	testing.expect(t, r1.origin_root == r2.origin_root && r1.total_ops == r2.total_ops, "Dual-run determinism failed")
	testing.expect(t, r1.arena2.abca_fossil_acc_gain >= 50, "Fossil inheritance must beat virgin on Phase 4 of A->B->C->A")
	testing.expect(t, r1.arena2.depth2_modular_ok, "Hierarchical Slot0->Slot1 depth-2 construction failed")
	testing.expect(t, r1.arena2.depth2_3way_ok, "Pure zero-intermediate 3-way depth-2 construction failed")
	testing.expect(t, r1.arena2.satisfice_awaken_ok, "Combined satisfice + awakening failed under frozen sealed holdout")
	testing.expect(t, r1.arena2.all_gel_err_zero && r1.arena2.b02_and_null_ok, "Gel conservation or B02/Null control failed")
	testing.expect(t, r1.arena3.rehab_rescued_ok && r1.arena3.gamers_contained_ok && r1.arena3.perm70_ok, "Jester's Parole Board arena failed")
	testing.expect(t, r1.arena4.ok, "64-seed multiple-comparison FDR audit failed")
	testing.expect(t, r1.all_ok, "Full MORPHOGENESIS-RELEVANCE-A002 report failed")
}
