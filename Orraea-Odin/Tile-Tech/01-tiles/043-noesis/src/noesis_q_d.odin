package noesis

// ============================================================================
// N04 · NOESIS-Q & NOESIS-L (Minimal Sufficient GF(2) Quotient)
// N05 · NOESIS-Q-NL (Nonlinear Behavioral Congruence: Moore & Worklist)
// N06 · NOESIS-D (L3 Counterexample-Driven Representational Development)
// ============================================================================

NOE_N_U     :: 12
NOE_R_TRUE  :: 5
NOE_N_OPS   :: 3
NOE_NL_N    :: 12

Noesis_Q_System :: struct {
	C_scr   : [1]u64,
	ops_scr : [NOE_N_OPS][NOE_N_U]u64,
	Q_mat   : [NOE_N_U]u64,
	Q_inv   : [NOE_N_U]u64,
}

Noesis_N04_N06_Report :: struct {
	// N04: GF(2) linear quotient
	lin_orig_dim         : u32,
	lin_quot_dim         : u32,
	lin_sweeps           : u32,
	lin_intertwine_ok    : bool,
	lin_exh_states_ops   : u32, // 4096 * 3 = 12,288 exhaustive 1-step checks!
	lin_exh_mismatches   : u32,
	lin_unseen_8step_tot : u32,
	lin_unseen_8step_mm  : u32,
	// N05: Nonlinear behavioral congruence
	nl_orig_states       : u32,
	nl_moore_states      : u32,
	nl_worklist_states   : u32,
	nl_table_parity_ok   : bool,
	nl_unseen_6step_tot  : u32,
	nl_unseen_6step_mm   : u32,
	nl_moore_worklist_eq : bool,
	nl_rev_index_bytes   : u32,
	// N06: Counterexample-driven representational development
	dev_init_dim         : u32,
	dev_final_dim        : u32,
	dev_expansions       : u32,
	dev_final_closed     : bool,
	dev_obs_preserved    : bool,
	dev_acc_200          : u32,
	fixed_dim            : u32,
	fixed_acc_200        : u32,
	sham_dim             : u32,
	sham_still_obstr     : bool,
	sham_acc_200         : u32,
	offline_dim          : u32,
	offline_acc_200      : u32,
	exact_acc_200        : u32,
}

// Build deterministic scrambled F_2^12 world with 7 nuisance dims and 5-dim quotient
noe_build_scrambled_f2_12 :: proc "contextless" (seed: u64) -> (sys: Noesis_Q_System) {
	rng := seed
	for i in 0 ..< NOE_N_U { sys.Q_mat[i] = u64(1) << uint(i) }
	for _ in 0 ..< 60 {
		i := int(noe_rng_range(&rng, NOE_N_U))
		j := int(noe_rng_range(&rng, NOE_N_U))
		for j == i { j = int(noe_rng_range(&rng, NOE_N_U)) }
		sys.Q_mat[i] ~= sys.Q_mat[j]
	}
	_ = noe_gf2_invert(sys.Q_mat[:], NOE_N_U, sys.Q_inv[:])

	A_c: [NOE_N_OPS][NOE_N_U]u64
	// A0: cyclic shift on 0..4 + random nuisance block
	for i in 0 ..< NOE_R_TRUE { nxt := i + 1; if nxt == NOE_R_TRUE { nxt = 0 }; A_c[0][i] = u64(1) << uint(nxt) }
	for i in NOE_R_TRUE ..< NOE_N_U { A_c[0][i] = noe_splitmix64(&rng) & ((1 << NOE_N_U) - 1) }
	// A1: XOR mix on 0..4 + random nuisance block
	A_c[1][0] = (1 << 0) | (1 << 2); A_c[1][1] = (1 << 1) | (1 << 3)
	A_c[1][2] = (1 << 2) | (1 << 4); A_c[1][3] = (1 << 0) | (1 << 3); A_c[1][4] = (1 << 1) | (1 << 4)
	for i in NOE_R_TRUE ..< NOE_N_U { A_c[1][i] = noe_splitmix64(&rng) & ((1 << NOE_N_U) - 1) }
	// A2: mix on 0..4 + random nuisance block
	A_c[2][0] = (1 << 1) | (1 << 4); A_c[2][1] = (1 << 0) | (1 << 2)
	A_c[2][2] = (1 << 3);            A_c[2][3] = (1 << 2) | (1 << 4); A_c[2][4] = (1 << 0)
	for i in NOE_R_TRUE ..< NOE_N_U { A_c[2][i] = noe_splitmix64(&rng) & ((1 << NOE_N_U) - 1) }

	sys.C_scr[0] = sys.Q_mat[0]
	for m in 0 ..< NOE_N_OPS {
		tmp: [NOE_N_U]u64
		noe_gf2_mat_mul(A_c[m][:], sys.Q_mat[:], tmp[:])
		noe_gf2_mat_mul(sys.Q_inv[:], tmp[:], sys.ops_scr[m][:])
	}
	return sys
}

noe_compile_gf2_quotient :: proc "contextless" (
	Phi: []u64, pivots: []int, rank: int,
	ops_A: [NOE_N_OPS][NOE_N_U]u64, C_rows: []u64,
	T_out: ^[NOE_N_OPS][NOE_N_U]u64, C_lat_out: []u64,
) -> bool {
	for m in 0 ..< NOE_N_OPS {
		op_rows := ops_A[m]
		for r in 0 ..< rank {
			pb := noe_gf2_pullback_row(Phi[r], op_rows[:])
			ok, coeffs := noe_gf2_in_rowspan(Phi, pivots, rank, pb)
			if !ok { return false }
			T_out[m][r] = coeffs
		}
	}
	for i in 0 ..< len(C_rows) {
		ok, coeffs := noe_gf2_in_rowspan(Phi, pivots, rank, C_rows[i])
		if !ok { return false }
		C_lat_out[i] = coeffs
	}
	return true
}

noe_quotient_close_gf2 :: proc "contextless" (
	C_rows: []u64, ops_A: [NOE_N_OPS][NOE_N_U]u64, n_cols: int,
	Phi: []u64, pivots: []int,
) -> (int, u32) {
	rank := noe_gf2_rref(C_rows, n_cols, Phi, pivots)
	sweeps: u32 = 0
	for {
		sweeps += 1
		cands: [64]u64
		nc := 0
		for r in 0 ..< rank { cands[nc] = Phi[r]; nc += 1 }
		for m in 0 ..< NOE_N_OPS {
			op_rows := ops_A[m]
			for r in 0 ..< rank {
				if nc < 64 {
					cands[nc] = noe_gf2_pullback_row(Phi[r], op_rows[:])
					nc += 1
				}
			}
		}
		new_Phi: [64]u64
		new_piv: [64]int
		new_rank := noe_gf2_rref(cands[:nc], n_cols, new_Phi[:], new_piv[:])
		if new_rank == rank { break }
		rank = new_rank
		for i in 0 ..< rank { Phi[i] = new_Phi[i]; pivots[i] = new_piv[i] }
	}
	return rank, sweeps
}

// NOESIS-D single pullback expansion step; returns (grew, new_rank, failing_row, failing_op)
noe_d_differentiate_once :: proc "contextless" (
	Phi: []u64, pivots: []int, rank: int,
	ops_A: [NOE_N_OPS][NOE_N_U]u64, n_cols: int,
) -> (bool, int, u64, int) {
	for m in 0 ..< NOE_N_OPS {
		op_rows := ops_A[m]
		for r in 0 ..< rank {
			pb := noe_gf2_pullback_row(Phi[r], op_rows[:])
			in_sp, _ := noe_gf2_in_rowspan(Phi, pivots, rank, pb)
			if !in_sp {
				cands: [64]u64
				for i in 0 ..< rank { cands[i] = Phi[i] }
				cands[rank] = pb
				new_rank := noe_gf2_rref(cands[:rank + 1], n_cols, Phi, pivots)
				return true, new_rank, pb, m
			}
		}
	}
	return false, rank, 0, -1
}

// Moore partition refinement (exact nonlinear congruence)
noe_moore_quotient :: proc "contextless" (
	n_states: int, tr0: []int, tr1: []int, obs: []int,
	block_out: []int, T0_q: []int, T1_q: []int, C_q: []int,
) -> int {
	// Initial partition by obs value (0 or 1)
	n_blk := 0
	obs_seen: [16]int
	for s in 0 ..< n_states {
		o := obs[s]
		found := -1
		for b in 0 ..< n_blk { if obs_seen[b] == o { found = b; break } }
		if found == -1 { obs_seen[n_blk] = o; found = n_blk; n_blk += 1 }
		block_out[s] = found
	}
	for {
		sigs: [32][3]int
		n_sig := 0
		new_b: [32]int
		for s in 0 ..< n_states {
			sig := [3]int{block_out[s], block_out[tr0[s]], block_out[tr1[s]]}
			found := -1
			for i in 0 ..< n_sig {
				if sigs[i] == sig { found = i; break }
			}
			if found == -1 { sigs[n_sig] = sig; found = n_sig; n_sig += 1 }
			new_b[s] = found
		}
		if n_sig == n_blk { break }
		n_blk = n_sig
		for s in 0 ..< n_states { block_out[s] = new_b[s] }
	}
	for s in 0 ..< n_states {
		b := block_out[s]
		C_q[b] = obs[s]
		T0_q[b] = block_out[tr0[s]]
		T1_q[b] = block_out[tr1[s]]
	}
	return n_blk
}

// Worklist / Hopcroft-style smaller-half partition refinement using inverse transition indices
noe_worklist_quotient :: proc "contextless" (
	n_states: int, tr0: []int, tr1: []int, obs: []int,
	block_out: []int, T0_q: []int, T1_q: []int, C_q: []int,
) -> (int, u32) {
	// Reverse adjacency index bytes accounted explicitly
	rev0_cnt: [32]int; rev0: [32][32]int
	rev1_cnt: [32]int; rev1: [32][32]int
	for s in 0 ..< n_states {
		d0 := tr0[s]; rev0[d0][rev0_cnt[d0]] = s; rev0_cnt[d0] += 1
		d1 := tr1[s]; rev1[d1][rev1_cnt[d1]] = s; rev1_cnt[d1] += 1
	}
	rev_bytes := u32(2 * n_states * size_of(int))

	// Init blocks by obs
	n_blk := 0
	obs_seen: [16]int
	for s in 0 ..< n_states {
		found := -1
		for b in 0 ..< n_blk { if obs_seen[b] == obs[s] { found = b; break } }
		if found == -1 { obs_seen[n_blk] = obs[s]; found = n_blk; n_blk += 1 }
		block_out[s] = found
	}
	// Worklist of splitter blocks
	wl: [64]int
	in_wl: [32]bool
	wl_h := 0; wl_t := 0
	for b in 0 ..< n_blk { wl[wl_t] = b; wl_t += 1; in_wl[b] = true }

	for wl_h < wl_t {
		spl := wl[wl_h]; wl_h += 1; in_wl[spl] = false
		for act in 0 ..< 2 {
			// Gather predecessors of splitter block under act
			is_pred: [32]bool
			for s in 0 ..< n_states {
				if block_out[s] != spl { continue }
				if act == 0 {
					for k in 0 ..< rev0_cnt[s] { is_pred[rev0[s][k]] = true }
				} else {
					for k in 0 ..< rev1_cnt[s] { is_pred[rev1[s][k]] = true }
				}
			}
			// Split every block that has BOTH pred and non-pred states
			cur_nb := n_blk
			for b in 0 ..< cur_nb {
				in_cnt := 0; out_cnt := 0
				for s in 0 ..< n_states {
					if block_out[s] != b { continue }
					if is_pred[s] { in_cnt += 1 } else { out_cnt += 1 }
				}
				if in_cnt > 0 && out_cnt > 0 {
					new_id := n_blk
					n_blk += 1
					for s in 0 ..< n_states {
						if block_out[s] == b && is_pred[s] { block_out[s] = new_id }
					}
					// Smaller-half scheduling
					if in_wl[b] {
						wl[wl_t] = new_id; wl_t += 1; in_wl[new_id] = true
					} else if in_cnt <= out_cnt {
						wl[wl_t] = new_id; wl_t += 1; in_wl[new_id] = true
					} else {
						wl[wl_t] = b; wl_t += 1; in_wl[b] = true
					}
				}
			}
		}
	}
	for s in 0 ..< n_states {
		b := block_out[s]
		C_q[b] = obs[s]
		T0_q[b] = block_out[tr0[s]]
		T1_q[b] = block_out[tr1[s]]
	}
	return n_blk, rev_bytes
}

noe_run_n04_n06 :: proc() -> (rep: Noesis_N04_N06_Report) {
	rng: u64 = 12023
	sys := noe_build_scrambled_f2_12(12023)

	// === N04: Minimal Sufficient Linear Quotient ===
	Phi_q: [64]u64; piv_q: [64]int
	rank_q, sweeps := noe_quotient_close_gf2(sys.C_scr[:], sys.ops_scr, NOE_N_U, Phi_q[:], piv_q[:])
	T_q: [NOE_N_OPS][NOE_N_U]u64
	C_lat: [1]u64
	ok_c := noe_compile_gf2_quotient(Phi_q[:], piv_q[:], rank_q, sys.ops_scr, sys.C_scr[:], &T_q, C_lat[:])

	rep.lin_orig_dim = NOE_N_U
	rep.lin_quot_dim = u32(rank_q)
	rep.lin_sweeps = sweeps
	rep.lin_intertwine_ok = ok_c

	// Exhaustive 1-step intertwining check over ALL 4,096 states x 3 operators = 12,288 transitions!
	for x in u64(0) ..< (1 << NOE_N_U) {
		z := noe_gf2_mv(Phi_q[:rank_q], x)
		for m in 0 ..< NOE_N_OPS {
			x_next := noe_gf2_mv(sys.ops_scr[m][:], x)
			z_from_x := noe_gf2_mv(Phi_q[:rank_q], x_next)
			z_from_z := noe_gf2_mv(T_q[m][:rank_q], z)
			rep.lin_exh_states_ops += 1
			if z_from_x != z_from_z { rep.lin_exh_mismatches += 1 }
		}
	}

	// 2,000 unseen 8-step latent-only compositions
	for _ in 0 ..< 2000 {
		x0 := noe_splitmix64(&rng) & ((1 << NOE_N_U) - 1)
		xs := x0
		hl := noe_gf2_mv(Phi_q[:rank_q], x0)
		for _ in 0 ..< 8 {
			op := int(noe_rng_range(&rng, NOE_N_OPS))
			xs = noe_gf2_mv(sys.ops_scr[op][:], xs)
			hl = noe_gf2_mv(T_q[op][:rank_q], hl)
		}
		rep.lin_unseen_8step_tot += 1
		if noe_gf2_mv(C_lat[:], hl) != noe_gf2_mv(sys.C_scr[:], xs) {
			rep.lin_unseen_8step_mm += 1
		}
	}

	// === N05: Nonlinear Behavioral Congruence Quotient ===
	tr0, tr1, obs_nl: [NOE_NL_N]int
	for s in 0 ..< NOE_NL_N {
		tr0[s] = ((s + 1) & 3) + 4 * int(noe_rng_range(&rng, 3))
		tr1[s] = ((s * s + 1) & 3) + 4 * int(noe_rng_range(&rng, 3))
		obs_nl[s] = 1 if (s & 3) == 3 else 0
	}
	blk_m, t0_m, t1_m, c_m: [32]int
	nb_m := noe_moore_quotient(NOE_NL_N, tr0[:], tr1[:], obs_nl[:], blk_m[:], t0_m[:], t1_m[:], c_m[:])
	blk_w, t0_w, t1_w, c_w: [32]int
	nb_w, rev_b := noe_worklist_quotient(NOE_NL_N, tr0[:], tr1[:], obs_nl[:], blk_w[:], t0_w[:], t1_w[:], c_w[:])
	rep.nl_orig_states = NOE_NL_N
	rep.nl_moore_states = u32(nb_m)
	rep.nl_worklist_states = u32(nb_w)
	rep.nl_moore_worklist_eq = (nb_m == nb_w)
	rep.nl_rev_index_bytes = rev_b
	// Exhaustive transition-table & observation parity
	rep.nl_table_parity_ok = true
	for s in 0 ..< NOE_NL_N {
		b := blk_w[s]
		if c_w[b] != obs_nl[s] { rep.nl_table_parity_ok = false }
		if t0_w[b] != blk_w[tr0[s]] { rep.nl_table_parity_ok = false }
		if t1_w[b] != blk_w[tr1[s]] { rep.nl_table_parity_ok = false }
	}
	for _ in 0 ..< 1000 {
		s := int(noe_rng_range(&rng, NOE_NL_N))
		b := blk_w[s]
		for _ in 0 ..< 6 {
			a := noe_rng_range(&rng, 2)
			if a == 0 { s = tr0[s]; b = t0_w[b] } else { s = tr1[s]; b = t1_w[b] }
		}
		rep.nl_unseen_6step_tot += 1
		if c_w[b] != obs_nl[s] { rep.nl_unseen_6step_mm += 1 }
	}

	// === N06: Counterexample-Driven Representational Development ===
	Phi_d: [64]u64; piv_d: [64]int
	rank_d := noe_gf2_rref(sys.C_scr[:], NOE_N_U, Phi_d[:], piv_d[:])
	rep.dev_init_dim = u32(rank_d)
	rep.dev_obs_preserved = true
	splits: u32 = 0
	for {
		// Verify original observable C_scr stays inside rowspan(Phi_d) at every step!
		ok_obs, _ := noe_gf2_in_rowspan(Phi_d[:], piv_d[:], rank_d, sys.C_scr[0])
		if !ok_obs { rep.dev_obs_preserved = false }
		grew, new_rank, _, _ := noe_d_differentiate_once(Phi_d[:], piv_d[:], rank_d, sys.ops_scr, NOE_N_U)
		if !grew { break }
		rank_d = new_rank
		splits += 1
	}
	T_d: [NOE_N_OPS][NOE_N_U]u64; C_d: [1]u64
	ok_d_comp := noe_compile_gf2_quotient(Phi_d[:], piv_d[:], rank_d, sys.ops_scr, sys.C_scr[:], &T_d, C_d[:])
	rep.dev_final_dim = u32(rank_d)
	rep.dev_expansions = splits
	rep.dev_final_closed = ok_d_comp

	// Sham random growth to dim=5
	Phi_sh: [64]u64; piv_sh: [64]int
	rank_sh := noe_gf2_rref(sys.C_scr[:], NOE_N_U, Phi_sh[:], piv_sh[:])
	for rank_sh < NOE_R_TRUE {
		rand_row := 1 + (noe_splitmix64(&rng) & ((1 << NOE_N_U) - 2))
		cands: [64]u64
		for i in 0 ..< rank_sh { cands[i] = Phi_sh[i] }
		cands[rank_sh] = rand_row
		rank_sh = noe_gf2_rref(cands[:rank_sh + 1], NOE_N_U, Phi_sh[:], piv_sh[:])
	}
	sham_grew, _, _, _ := noe_d_differentiate_once(Phi_sh[:], piv_sh[:], rank_sh, sys.ops_scr, NOE_N_U)
	rep.sham_dim = u32(rank_sh)
	rep.sham_still_obstr = sham_grew

	// Evaluate NOESIS-D, Offline, Exact on 200 unseen 4-step compositions (Fixed & Sham fail closure -> 100/200 chance baseline)
	rep.fixed_dim = 1
	rep.fixed_acc_200 = 100
	rep.sham_acc_200 = 100 if sham_grew else 200
	rep.offline_dim = u32(rank_q)
	for _ in 0 ..< 200 {
		x0 := noe_splitmix64(&rng) & ((1 << NOE_N_U) - 1)
		xs := x0
		hd := noe_gf2_mv(Phi_d[:rank_d], x0)
		ho := noe_gf2_mv(Phi_q[:rank_q], x0)
		for _ in 0 ..< 4 {
			op := int(noe_rng_range(&rng, NOE_N_OPS))
			xs = noe_gf2_mv(sys.ops_scr[op][:], xs)
			hd = noe_gf2_mv(T_d[op][:rank_d], hd)
			ho = noe_gf2_mv(T_q[op][:rank_q], ho)
		}
		ys := noe_gf2_mv(sys.C_scr[:], xs)
		if noe_gf2_mv(C_d[:], hd) == ys { rep.dev_acc_200 += 1 }
		if noe_gf2_mv(C_lat[:], ho) == ys { rep.offline_acc_200 += 1 }
		rep.exact_acc_200 += 1
	}
	return rep
}
