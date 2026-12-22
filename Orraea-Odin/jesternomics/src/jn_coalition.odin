package jesternomics

// ── Track 2 · J-03 Exact 128-Coalition Lattice, 5,040 Shapley & 448-Op Mobius ──
// Zero floats. Exact integer arithmetic over all 2^7 = 128 coalitions.
// Cross-checks direct 128-subset Shapley against exhaustive 5,040 (7!) permutation enumeration!

J03_BUDGETS := [6]i32{700, 1400, 2800, 5600, 11200, 20000}

J03_Game_Report :: struct {
	budget:             i32,
	grand_forced:       i32,
	opt_max:            i32,
	best_mask_first:    int,
	best_mask_count:    int,
	forced_min_phi5040: i64,
	opt_min_phi5040:    i64,
	trunc_err_k2:       i32,
	trunc_err_k3:       i32,
	full_recon_err:     i32,
	perm_mismatch:      int,
	conservation_ok:    bool,
	forced_lattice:     Coalition_Lattice_512,
	opt_lattice:        Coalition_Lattice_512,
	forced_credit:      Coalition_Credit_64,
	opt_credit:         Coalition_Credit_64,
}

J03_Report :: struct {
	games:               [6]J03_Game_Report,
	select_trunc_k2:     i32,
	select_trunc_k3:     i32,
	select_phi5040:      [7]i64,
	fourth_trunc_k2:     i32,
	fourth_trunc_k3:     i32,
	fourth_phi5040:      [7]i64,
	total_perm_mismatch: int,
	total_recon_err:     int,
}

// Direct 128-subset integer Shapley over common denominator 7! = 5,040.
jn_shapley_direct_5040 :: proc "contextless" (v: ^[128]i32) -> (phi: [7]i64) {
	for i in 0..<7 {
		bi := 1 << uint(i)
		sum: i64 = 0
		for s in 0..<128 {
			if (s & bi) != 0 do continue
			sz := jn_popcnt7(s)
			w := FACT7[sz] * FACT7[6 - sz]
			sum += w * i64(v[s | bi] - v[s])
		}
		phi[i] = sum
	}
	return phi
}

// Exhaustive 5,040 (7!) permutation Shapley verifier (Heap's / iterative next_permutation).
jn_shapley_perm_5040 :: proc "contextless" (v: ^[128]i32) -> (phi: [7]i64) {
	p := [7]int{0, 1, 2, 3, 4, 5, 6}
	for {
		s := 0
		for idx in 0..<7 {
			r := p[idx]
			t := s | (1 << uint(r))
			phi[r] += i64(v[t] - v[s])
			s = t
		}
		// next lexicographic permutation of p
		i := 5
		for i >= 0 && p[i] >= p[i + 1] do i -= 1
		if i < 0 do break
		j := 6
		for p[j] <= p[i] do j -= 1
		p[i], p[j] = p[j], p[i]
		l := i + 1; r := 6
		for l < r { p[l], p[r] = p[r], p[l]; l += 1; r -= 1 }
	}
	return phi
}

// Exact 448-op (7 * 2^6) Mobius inclusion-exclusion transform + truncation errors (k=2, k=3, full).
jn_mobius_and_trunc :: proc "contextless" (v: ^[128]i32) -> (d: [128]i32, err_k2, err_k3, full_err: i32) {
	d = v^
	for i in 0..<7 {
		bi := 1 << uint(i)
		for m in 0..<128 {
			if (m & bi) != 0 do d[m] -= d[m ~ bi]
		}
	}
	for m in 0..<128 {
		s2, s3, sf: i32
		for j in 0..<128 {
			if (j & m) != j do continue
			sz := jn_popcnt7(j)
			sf += d[j]
			if sz <= 2 do s2 += d[j]
			if sz <= 3 do s3 += d[j]
		}
		e2 := abs(v[m] - s2); if e2 > err_k2 do err_k2 = e2
		e3 := abs(v[m] - s3); if e3 > err_k3 do err_k3 = e3
		ef := abs(v[m] - sf); if ef > full_err do full_err = ef
	}
	return
}

// Evaluate one game over a subset of targets (pass start=0, count=ws.tgt_cnt for full 270,
// or an index slice for Arena B dev/holdout partitions!).
jn_eval_game_subset :: proc "contextless" (ws: ^J02B_Workspace, target_indices: []int, budget: i32) -> (rep: J03_Game_Report) {
	rep.budget = budget
	v: [128]i32
	for m in 0..<128 {
		cnt := max(1, jn_popcnt7(m))
		cap := budget / i32(cnt)
		solved: i32 = 0
		for ti in target_indices {
			ok := false
			for k in 0..<128 {
				if (k & m) == k && ws.route_min_rank[ti][k] <= cap {
					ok = true
					break
				}
			}
			if ok do solved += 1
		}
		v[m] = solved
	}
	// Optional participation ceiling V_B*(S) = max_{T <= S} V_B(T)
	opt := v
	for i in 0..<7 {
		bi := 1 << uint(i)
		for m in 0..<128 {
			if (m & bi) != 0 && opt[m ~ bi] > opt[m] {
				opt[m] = opt[m ~ bi]
			}
		}
	}
	rep.forced_lattice.values = v
	rep.opt_lattice.values = opt
	rep.grand_forced = v[127]
	best_v: i32 = 0
	for m in 0..<128 { if v[m] > best_v do best_v = v[m] }
	rep.opt_max = best_v
	rep.best_mask_first = -1
	for m in 0..<128 {
		if v[m] == best_v {
			if rep.best_mask_first < 0 do rep.best_mask_first = m
			rep.best_mask_count += 1
		}
	}

	phi_f := jn_shapley_direct_5040(&v)
	phi_fp := jn_shapley_perm_5040(&v)
	phi_o := jn_shapley_direct_5040(&opt)
	phi_op := jn_shapley_perm_5040(&opt)

	sum_f, sum_o: i64 = 0, 0
	fmin := phi_f[0]; omin := phi_o[0]
	for i in 0..<7 {
		if phi_f[i] != phi_fp[i] do rep.perm_mismatch += 1
		if phi_o[i] != phi_op[i] do rep.perm_mismatch += 1
		if phi_f[i] < fmin do fmin = phi_f[i]
		if phi_o[i] < omin do omin = phi_o[i]
		sum_f += phi_f[i]; sum_o += phi_o[i]
	}
	rep.forced_min_phi5040 = fmin
	rep.opt_min_phi5040 = omin
	rep.conservation_ok = (sum_f == 5040 * i64(v[127] - v[0])) && (sum_o == 5040 * i64(opt[127] - opt[0]))
	rep.forced_credit = Coalition_Credit_64{phi5040 = phi_f, grand_gain = v[127] - v[0]}
	rep.opt_credit    = Coalition_Credit_64{phi5040 = phi_o, grand_gain = opt[127] - opt[0]}

	_, e2, e3, ef := jn_mobius_and_trunc(&v)
	_, _, _, efo := jn_mobius_and_trunc(&opt)
	rep.trunc_err_k2 = e2
	rep.trunc_err_k3 = e3
	rep.full_recon_err = max(ef, efo)
	return rep
}

jn_run_j03_baseline :: proc "contextless" (ws: ^J02B_Workspace) -> (rep: J03_Report) {
	all_idx: [512]int
	for i in 0..<ws.tgt_cnt do all_idx[i] = i
	slice_idx := all_idx[:ws.tgt_cnt]

	for bi in 0..<6 {
		g := jn_eval_game_subset(ws, slice_idx, J03_BUDGETS[bi])
		rep.games[bi] = g
		rep.total_perm_mismatch += g.perm_mismatch
		rep.total_recon_err += int(g.full_recon_err)
	}

	// select_triple control: V(m) = 100 iff (m & 7) == 7
	vs: [128]i32
	for m in 0..<128 do vs[m] = 100 if (m & 7) == 7 else 0
	_, se2, se3, sef := jn_mobius_and_trunc(&vs)
	rep.select_trunc_k2 = se2
	rep.select_trunc_k3 = se3
	rep.select_phi5040 = jn_shapley_direct_5040(&vs)
	rep.total_recon_err += int(sef)

	// fourth_order control: V(m) = 100 iff (m & 15) == 15
	vf: [128]i32
	for m in 0..<128 do vf[m] = 100 if (m & 15) == 15 else 0
	_, fe2, fe3, fef := jn_mobius_and_trunc(&vf)
	rep.fourth_trunc_k2 = fe2
	rep.fourth_trunc_k3 = fe3
	rep.fourth_phi5040 = jn_shapley_direct_5040(&vf)
	rep.total_recon_err += int(fef)
	return rep
}
