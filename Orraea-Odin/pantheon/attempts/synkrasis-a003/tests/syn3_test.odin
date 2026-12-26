package syn3_tests

import "core:testing"
import syn "../src"

@(test)
test_general_n_walsh_b_inv_vs_live_fwht :: proc(t: ^testing.T) {
	dims := [4]int{4, 8, 16, 32}
	for n in dims {
		env := syn.Syn3_Env{n = n, op_gen = 1}
		rng := syn.syn3_rng_init(u64(n * 1009))
		x: [syn.MAX_N]i64
		for i in 0 ..< n { x[i] = 1 }
		for r in 1 ..< n {
			env.a_mat[0][r] = i64(syn.syn3_rng_range(&rng, 21)) - 10
		}
		if n == 4 {
			env.a_mat[0][1] = 7; env.a_mat[0][2] = 7; env.a_mat[0][3] = -7
		}
		cache: syn.Syn3_Baseline_Cache
		bill: syn.Syn3_Bill
		b: [syn.MAX_N]i64
		testing.expect(t, syn.syn3_acquire_full_b(&env, x[:n], 0, &cache, b[:n], &bill))
		if n == 4 {
			testing.expect_value(t, b[1], i64(0))
			testing.expect_value(t, b[2], i64(0))
			testing.expect_value(t, b[3], i64(14))
		}
		// Shared baseline reused for all N-2 probes after the first!
		testing.expect_value(t, cache.op_gen, u32(1))
		testing.expect_value(t, bill.cache_hits, u64(n - 2))

		v1, v2: [syn.MAX_N]i64
		testing.expect(t, syn.syn3_reconstruct_exact_b_inv(b[:n], n, v1[:n], &bill))
		testing.expect(t, syn.syn3_reconstruct_live_fwht(b[:n], n, v2[:n], &bill))
		for r in 1 ..< n {
			testing.expect_value(t, v1[r], env.a_mat[0][r])
			testing.expect_value(t, v2[r], env.a_mat[0][r])
		}
		// General B^T * lam = q witness check (billed!)
		lam, q: [syn.MAX_N]i64
		for i in 1 ..< n { lam[i] = 2; q[i] = 1 }
		full_mask := u32(1) << uint(n) - 2
		testing.expect(t, syn.syn3_verify_general_witness(n, lam[:n], i64(n), q[:n], full_mask, &bill))
		testing.expect(t, bill.witness_ops > 0)
		testing.expect(t, bill.fwht_ops > 0)
	}
}

@(test)
test_overflow_refusal_and_edge_retirement :: proc(t: ^testing.T) {
	bill: syn.Syn3_Bill
	_, ok := syn.syn3_checked_add(max(i64) - 2, 10, &bill)
	testing.expect(t, !ok && bill.overflow_hits == 1)

	st := syn.Syn3_State{n = 8}
	syn.syn3_update_edge(&st, 0, 3, true)
	testing.expect(t, syn.syn3_coloring_valid(&st))
	testing.expect_value(t, st.bill.edge_adds, u64(1))
	syn.syn3_update_edge(&st, 0, 3, false)
	testing.expect_value(t, st.bill.edge_retires, u64(1))
	testing.expect_value(t, st.adj[0], u32(0))
}

@(test)
test_kodi_and_coldh_snapshot :: proc(t: ^testing.T) {
	st := syn.Syn3_State{n = 8, op_gen = 2, topo_gen = 3, replay_hash = 0x1234_5678}
	cands := [4]i64{0, 7, 14, 7}
	s_amb, _ := syn.syn3_kodi_discriminate(&st, cands[:], 7)
	testing.expect_value(t, s_amb, syn.Syn3_Kodi_Status.Ambiguous_Multi)
	s_uni, _ := syn.syn3_kodi_discriminate(&st, cands[:], 14)
	testing.expect_value(t, s_uni, syn.Syn3_Kodi_Status.Unique_Candidate)
	s_mis, _ := syn.syn3_kodi_discriminate(&st, cands[:], 99)
	testing.expect_value(t, s_mis, syn.Syn3_Kodi_Status.Bank_Miss)

	ch := syn.syn3_run_coldh_seal_verify(&st)
	testing.expect(t, ch.verified)
}
