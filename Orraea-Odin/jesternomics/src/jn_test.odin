package jesternomics

import "core:mem"
import "core:testing"

@(test)
test_jn_struct_abi :: proc(t: ^testing.T) {
	testing.expect(t, size_of(Coalition_Lattice_512) == 512 && align_of(Coalition_Lattice_512) == 64)
	testing.expect(t, size_of(Coalition_Credit_64) == 64 && align_of(Coalition_Credit_64) == 64)
	testing.expect(t, size_of(Router_State_64) == 64 && align_of(Router_State_64) == 64)
	testing.expect(t, size_of(Molt_Ledger_64) == 64 && align_of(Molt_Ledger_64) == 64)
	testing.expect(t, size_of(Jester_Economy_Core) <= 32768)
}

@(test)
test_jn_j02b_and_j03_exact_landmarks :: proc(t: ^testing.T) {
	ws := new(J02B_Workspace)
	defer free(ws)
	jn_build_j02b_workspace(ws)
	j2 := jn_run_j02b_baseline(ws)

	// Match PreGO-01 receipt.json exact integer landmarks!
	exp_u := [7]int{182, 107, 126, 57, 482, 27, 817}
	exp_e := [7]int{411, 281, 258, 281, 1062, 40, 1486}
	testing.expect(t, j2.bank_unique == exp_u)
	testing.expect(t, j2.bank_evals == exp_e)
	testing.expect(t, j2.total_targets == 270)
	testing.expect(t, j2.isolated_tot == 30 && j2.round2_tot == 90 && j2.serial_tot == 90 && j2.unified_tot == 150)
	testing.expect(t, j2.serial_eq_r2)
	testing.expect(t, j2.index_audit.and_mismatches == 0 && j2.index_audit.multimap_missed == 0 && j2.index_audit.last_only_missed >= 480)

	j3 := jn_run_j03_baseline(ws)
	testing.expect(t, j3.total_perm_mismatch == 0 && j3.total_recon_err == 0)
	testing.expect(t, j3.games[0].grand_forced == 34 && j3.games[0].opt_max == 96)
	testing.expect(t, j3.games[0].trunc_err_k2 == 92 && j3.games[0].trunc_err_k3 == 258)
	testing.expect(t, j3.games[0].forced_min_phi5040 < 0 && j3.games[0].opt_min_phi5040 >= 0)
	testing.expect(t, j3.games[1].grand_forced == 108 && j3.games[1].opt_max == 150)
	testing.expect(t, j3.games[2].grand_forced == 126 && j3.games[2].opt_max == 150)
	testing.expect(t, j3.select_trunc_k2 == 100 && j3.select_trunc_k3 == 0 && j3.select_phi5040[0] == 168000)
	testing.expect(t, j3.fourth_trunc_k2 == 100 && j3.fourth_trunc_k3 == 100 && j3.fourth_phi5040[0] == 126000)
}

@(test)
test_jn_zero_warm_alloc_256_cycles :: proc(t: ^testing.T) {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	alloc := mem.tracking_allocator(&track)

	ws := new(J02B_Workspace, alloc)
	defer free(ws, alloc)
	jn_build_j02b_workspace(ws)
	books := jn_build_books(false)
	seed_one := [1]u64{42}

	c0 := track.total_allocation_count
	b0 := track.total_memory_allocated
	sink: u64 = 0
	for i in 0..<256 {
		_ = jn_run_j04_seeds(&books, seed_one[:], .Novel, .Sentinel_Molt)
		sink += jn_molt_episode(u64(50000 + i), 0, .Adaptive, 2).cost
		if i % 32 == 0 {
			_, _, _, _ = grade_set_xor(ws, ws.banks[5].ht[:])
		}
	}
	testing.expect(t, sink > 0)
	testing.expect(t, track.total_allocation_count == c0)
	testing.expect(t, track.total_memory_allocated == b0)
	testing.expect(t, len(track.bad_free_array) == 0)
}
