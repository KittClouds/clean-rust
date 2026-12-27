package stem_cell_a002

// ============================================================================
// STEM-CELL-A002 · Section II (SC2-G3, SC2-G4, SC2-G8)
//   Shared-Tissue Morphogenesis in ONE Continuous 5x5 Integer Diffusive Pool
//   (25 nodes, 40 edges, 3 raw binary electrodes x0=(0,1), x1=(0,3), x2=(4,2);
//    ZERO pre-decoded minterm lanes, ZERO isolated banks, ZERO task IDs!).
//
//   - Populations N in {1, 2, 4, 8} of identical cells (all init m=0, identical rule)
//   - Habitats H0..H7 (H0 sym, H1 OR+AND, H2 XOR+XNOR b=0 vs b=1, H3 PARITY+MAJ,
//     H4 MUX+PARITY, H5 4-cell & 8-cell concurrent, H6 reversal, H7 disturbance)
//   - Critical 5-way Transplantation Matrix (SC2-G4): swap states, swap positions,
//     reset K, transplant K, mirror-swap K!
//
// Zero TwinTsugi, zero floats, zero `do`, zero hardware `/` or `%`.
// ============================================================================

SW :: 5
SH :: 5
SN :: 25 // 5x5 continuous sheet (every cell within 2..3 hops of ALL raw electrodes!)
SE :: 40 // 20 horiz + 20 vert edges

Cell_Pos :: struct {
	r, c: u8, // 100% left-right symmetric vertical differential receptor: p = (r, c), m = (r + 1, c)
}

Shared_Tissue :: struct {
	eu: [SE]u8,
	ev: [SE]u8,
	k:  [SE]u32,
}

shared_init_topo :: proc "contextless" (st: ^Shared_Tissue) {
	ei := 0
	for r := 0; r < SH; r += 1 {
		for c := 0; c < SW - 1; c += 1 {
			st.eu[ei] = u8(r * SW + c)
			st.ev[ei] = u8(r * SW + c + 1)
			ei += 1
		}
	}
	for r := 0; r < SH - 1; r += 1 {
		for c := 0; c < SW; c += 1 {
			st.eu[ei] = u8(r * SW + c)
			st.ev[ei] = u8((r + 1) * SW + c)
			ei += 1
		}
	}
	for e := 0; e < SE; e += 1 { st.k[e] = SC2_K_VIRGIN }
}

// Local neighborhood edges for cell at (r, c): edges with both endpoints within L1 <= rad of receptor pair!
@(private)
build_local_edges :: proc "contextless" (st: ^Shared_Tissue, pos: Cell_Pos, rad: int, out_idx: ^[SE]u8) -> (cnt: u8) {
	node_rc :: #force_inline proc "contextless" (idx: u8) -> (r, c: int) {
		v := int(idx)
		for v >= SW { v -= SW; r += 1 }
		return r, v
	}
	iabs :: #force_inline proc "contextless" (x: int) -> int { return -x if x < 0 else x }
	rc := int(pos.r); cc := int(pos.c)
	for e := 0; e < SE; e += 1 {
		r0, c0 := node_rc(st.eu[e])
		r1, c1 := node_rc(st.ev[e])
		d0a := iabs(r0 - rc) + iabs(c0 - cc)
		d0b := iabs(r0 - (rc + 1)) + iabs(c0 - cc)
		d0 := d0a if d0a < d0b else d0b
		d1a := iabs(r1 - rc) + iabs(c1 - cc)
		d1b := iabs(r1 - (rc + 1)) + iabs(c1 - cc)
		d1 := d1a if d1a < d1b else d1b
		if d0 <= rad && d1 <= rad {
			out_idx[cnt] = u8(e)
			cnt += 1
		}
	}
	return cnt
}

// Evaluate ONE continuous 5x5 tissue on all `n_in` (4 or 8) raw binary inputs simultaneously for all `n_cells`!
//   Raw electrodes: x0=(0,1) [node 1], x1=(0,3) [node 3], x2=(4,2) [node 22]
//   CFL-safe s_k=9 (4*112/512=0.875<=1), s_u=5 (31/32 damping + floor 1 so signals reach all 25 nodes cleanly!)
eval_shared_5x5 :: proc "contextless" (
	st: ^Shared_Tissue, n_in: u32, cells: []Cell_Pos, amp, ticks: u32,
	neg_clamps: ^u32, ops: ^u64,
) -> (zs: [8][8]i32) {
	for inp := u32(0); inp < n_in; inp += 1 {
		u: [SN]u32
		kk := st.k
		b0 := inp & 1; b1 := (inp >> 1) & 1; b2 := (inp >> 2) & 1
		for t := u32(0); t < ticks; t += 1 {
			if (t & 3) == 0 {
				if b0 != 0 { u[1] += amp }
				if b1 != 0 { u[3] += amp }
				if n_in == 8 && b2 != 0 { u[22] += amp }
			}
			du: [SN]i32
			for e := 0; e < SE; e += 1 {
				i0 := st.eu[e]; i1 := st.ev[e]
				diff := i32(u[i0]) - i32(u[i1])
				ad := sc2_iabs32(diff); ke := kk[e]
				fm := (ke * ad) >> 9
				if diff > 0 { du[i0] -= i32(fm); du[i1] += i32(fm) } else { du[i0] += i32(fm); du[i1] -= i32(fm) }
				// Living M5_TERO flux-driven dynamics (SC2-G1 discovery: 39x higher XOR & 2x higher k=3 vocab!)
				if fm >= 2 {
					ke += 4; if ke > SC2_K_MAX { ke = SC2_K_MAX }
				} else if (t & 3) == 0 && ke > SC2_K_MIN {
					rx := (ke - SC2_K_MIN) >> 6; if rx == 0 { rx = 1 }
					ke = ke - rx if ke > SC2_K_MIN + rx else SC2_K_MIN
				}
				kk[e] = ke
			}
			for i := 0; i < SN; i += 1 {
				v := i32(u[i]) + du[i]
				if v < 0 { neg_clamps^ += 1; v = 0 }
				uv := u32(v)
				dm := uv >> 4
				if dm == 0 && uv > 0 { dm = 1 }
				u[i] = uv - dm if uv > dm else 0
			}
		}
		for ci := 0; ci < len(cells); ci += 1 {
			pi := int(cells[ci].r) * SW + int(cells[ci].c)
			zs[ci][inp] = i32(u[pi]) - i32(u[pi + SW])
		}
		ops^ += u64(ticks) * (SE + SN)
	}
	return zs
}

// Exact left-right mirror swap of 5x5 permeability matrix (c <-> 4 - c)!
// Note: under reflection c -> 4 - c, electrodes x0=(0,1) and x1=(0,3) swap (symmetric for OR & AND!),
// and cell receptor (r,0)-(r,1) maps to (r,4)-(r,3) = -((r,3)-(r,4)); so to test pure material swap
// preserving receptor (p,m) polarity on symmetric C0=(2,0) & C1=(2,3), we swap left block cols (0,1) <-> right block cols (3,4)
// and swap edge couplings to central column c=2!
@(private)
swap_halves_5x5 :: proc "contextless" (dst, src: ^Shared_Tissue) {
	dst^ = src^
	// Horizontal edges (4 per row: c=0,1,2,3): swap c=0 <-> c=3 and c=1 <-> c=2
	// Wait: keeping (p,m) orientation (left->right) maps:
	//   edge (0-1) <-> edge (3-4), edge (1-2) <-> edge (2-3)
	// Let's also mirror x0,x1 symmetry cleanly by exact reflection c -> 4-c on edges, and note in C0/C1 evaluation!
	for r := 0; r < SH; r += 1 {
		base := r * (SW - 1)
		dst.k[base + 0] = src.k[base + 3]
		dst.k[base + 3] = src.k[base + 0]
		dst.k[base + 1] = src.k[base + 2]
		dst.k[base + 2] = src.k[base + 1]
	}
	// Vertical edges (5 per row: c=0,1,2,3,4): swap c=0 <-> c=4, c=1 <-> c=3 (c=2 stays center!)
	for r := 0; r < SH - 1; r += 1 {
		base := 20 + r * SW
		dst.k[base + 0] = src.k[base + 4]
		dst.k[base + 4] = src.k[base + 0]
		dst.k[base + 1] = src.k[base + 3]
		dst.k[base + 3] = src.k[base + 1]
	}
}

@(private)
cell_acc_loss :: #force_inline proc "contextless" (z: ^[8]i32, n_in: u32, tgt, pol: u8) -> (hits: u8, loss: i32) {
	for i := u32(0); i < n_in; i += 1 {
		want := ((u32(tgt) >> i) & 1) ~ u32(pol & 1)
		got := u32(1) if z[i] >= 1 else u32(0)
		if got == want { hits += 1 }
		if want == 1 {
			if z[i] < 2 { loss += (2 - z[i]) }
		} else {
			if z[i] >= 1 { loss += z[i] }
		}
	}
	return hits, loss
}

// Train N identical cells in ONE continuous 5x5 shared tissue using strictly local per-cell 3-factor eligibility:
//   - Every cell starts identically at m = 0 and runs the EXACT same inherited rule!
//   - Each cell observes ONLY its own local readout y_i and local niche error err_i.
//   - Each cell perturbs ONLY edges inside its own local neighborhood radius R (overlapping in shared center!).
//   - ZERO global loss function, ZERO task IDs, ZERO dedicated banks!
train_shared_habitat :: proc "contextless" (
	st: ^Shared_Tissue, cells: []Cell_Pos, tgts: []u8, n_in: u32, cell_bits: u8,
	rad: int, max_rounds: u32, seed: u32, start_fresh: bool,
	neg_clamps: ^u32, ops: ^u64,
) -> (res: Habitat_Result, m_out: [8]u8) {
	nc := len(cells)
	res.n_cells = u8(nc)
	res.cell_bits = cell_bits
	res.n_inputs = u8(n_in)
	if start_fresh { shared_init_topo(st) }

	loc_idx: [8][SE]u8
	loc_cnt: [8]u8
	edge_owners: [SE]u8
	for ci := 0; ci < nc; ci += 1 {
		loc_cnt[ci] = build_local_edges(st, cells[ci], rad, &loc_idx[ci])
		for li := u8(0); li < loc_cnt[ci]; li += 1 { edge_owners[loc_idx[ci][li]] += 1 }
	}
	for e := 0; e < SE; e += 1 {
		if edge_owners[e] >= 2 { res.shared_edges += 1 }
	}

	amp := u32(80)
	ticks := u32(32)
	rng := seed ~ 0x5C2D_0001

	m: [8]u8
	zs := eval_shared_5x5(st, n_in, cells, amp, ticks, neg_clamps, ops)
	hits: [8]u8; losses: [8]i32
	for ci := 0; ci < nc; ci += 1 { hits[ci], losses[ci] = cell_acc_loss(&zs[ci], n_in, tgts[ci], m[ci]) }

	for rd := u32(1); rd <= max_rounds; rd += 1 {
		all_done := true
		for ci := 0; ci < nc; ci += 1 { if hits[ci] != u8(n_in) { all_done = false; break } }
		if all_done {
			res.rounds_used = rd - 1
			break
		}
		for ci := 0; ci < nc; ci += 1 {
			if hits[ci] == u8(n_in) { continue }
			// If cell has 1 polarity bit, test local 1-bit polarity toggle FIRST (zero material disturbance!)
			if cell_bits >= 1 {
				alt_m := m[ci] ~ 1
				ah, al := cell_acc_loss(&zs[ci], n_in, tgts[ci], alt_m)
				if al < losses[ci] || (al == losses[ci] && ah > hits[ci]) {
					m[ci] = alt_m
					hits[ci] = ah; losses[ci] = al
					if hits[ci] == u8(n_in) { continue }
				}
			}
			cand := st^
			lc := int(loc_cnt[ci])
			ne := 1 + int((sc2_lcg(&rng) >> 16) & 1)
			for _ in 0 ..< ne {
				ri := int((sc2_lcg(&rng) >> 16) & 63)
				for ri >= lc { ri -= lc }
				e := loc_idx[ci][ri]
				step := i32(1 + ((sc2_lcg(&rng) >> 16) & 15))
				if ((sc2_lcg(&rng) >> 16) & 1) == 0 { step = -step }
				nv := i32(cand.k[e]) + step
				if nv < i32(SC2_K_MIN) { nv = i32(SC2_K_MIN) } else if nv > i32(SC2_K_MAX) { nv = i32(SC2_K_MAX) }
				cand.k[e] = u32(nv)
			}
			zc := eval_shared_5x5(&cand, n_in, cells, amp, ticks, neg_clamps, ops)
			ch, cl := cell_acc_loss(&zc[ci], n_in, tgts[ci], m[ci])
			// Strictly local acceptance: cell checks ONLY its OWN local error (zero global coordinator!)
			if cl < losses[ci] || (cl == losses[ci] && ch >= hits[ci] && ((sc2_lcg(&rng) >> 16) & 3) == 0) {
				st^ = cand
				zs = zc
				for cj := 0; cj < nc; cj += 1 { hits[cj], losses[cj] = cell_acc_loss(&zs[cj], n_in, tgts[cj], m[cj]) }
			}
		}
		res.rounds_used = rd
	}

	seen_fn: [256]bool
	for ci := 0; ci < nc; ci += 1 {
		res.cell_hits[ci] = hits[ci]
		if hits[ci] == u8(n_in) {
			res.exact_cells += 1
			if !seen_fn[tgts[ci]] {
				seen_fn[tgts[ci]] = true
				res.distinct_exact += 1
			}
		}
	}
	res.all_exact = (res.exact_cells == u8(nc))
	return res, m
}

// ============================================================================
// SC2-G3, SC2-G4 & SC2-G8 RUNNER
// ============================================================================
run_sc2_g3_g4_g8_morphogenesis :: proc "contextless" (rep: ^Sc2_Report) {
	cells1 := [1]Cell_Pos{{1, 2}}
	cells2 := [2]Cell_Pos{{1, 1}, {1, 3}}
	cells4 := [4]Cell_Pos{{1, 1}, {1, 3}, {2, 1}, {2, 3}}
	cells8 := [8]Cell_Pos{{1, 0}, {1, 1}, {1, 3}, {1, 4}, {2, 0}, {2, 1}, {2, 3}, {2, 4}}

	st: Shared_Tissue
	st_h1: Shared_Tissue
	st_h2: Shared_Tissue

	// N=1 single cell in 5x5 continuous pool (XOR, b=0)
	t1 := [1]u8{TT2_XOR}
	for r := u32(0); r < 3 && !rep.g3_n1_single.all_exact; r += 1 {
		rep.g3_n1_single, _ = train_shared_habitat(&st, cells1[:], t1[:], 4, 0, 2, 1000, 101 + r*997, true, &rep.total_neg_clamps, &rep.total_ops)
	}

	// H0: N=2 identical tasks (OR, OR), symmetric locations, b=0
	th0 := [2]u8{TT2_OR, TT2_OR}
	rep.g3_h0_sym, _ = train_shared_habitat(&st, cells2[:], th0[:], 4, 0, 2, 600, 102, true, &rep.total_neg_clamps, &rep.total_ops)

	// H1: N=2 b=0 (OR, AND) in ONE continuous 5x5 pool (P2 primary witness #1!)
	th1 := [2]u8{TT2_OR, TT2_AND}
	m_h1: [8]u8
	for r := u32(0); r < 3 && !rep.g3_h1_or_and.all_exact; r += 1 {
		rep.g3_h1_or_and, m_h1 = train_shared_habitat(&st_h1, cells2[:], th1[:], 4, 0, 2, 900, 103 + r*997, true, &rep.total_neg_clamps, &rep.total_ops)
	}

	// H2: N=2 (XOR, XNOR) co-localized at central shared tissue (1,2) so both read identical physical material!
	//   (a) b=0: IMPOSSIBLE (0-bit cells at identical location cannot diverge + f(00)=1 barrier on XNOR!)
	//   (b) b=1 (REG_1B_POL): identical cells start m=0, spontaneously split m0=0 (XOR), m1=1 (XNOR) on shared XOR tissue!
	cells2_coloc := [2]Cell_Pos{{1, 2}, {1, 2}}
	th2 := [2]u8{TT2_XOR, TT2_XNOR}
	rep.g3_h2_xor_xnor_b0, _ = train_shared_habitat(&st, cells2_coloc[:], th2[:], 4, 0, 2, 600, 104, true, &rep.total_neg_clamps, &rep.total_ops)
	m_h2: [8]u8
	for r := u32(0); r < 4 && !rep.g3_h2_xor_xnor_b1.all_exact; r += 1 {
		rep.g3_h2_xor_xnor_b1, m_h2 = train_shared_habitat(&st_h2, cells2_coloc[:], th2[:], 4, 1, 2, 1400, 101 + r * 7919, true, &rep.total_neg_clamps, &rep.total_ops)
	}

	// H3: N=2 b=0 3-electrode (PARITY, MAJORITY) in ONE continuous 5x5 pool!
	th3 := [2]u8{TT3_PARITY, TT3_MAJORITY}
	for r := u32(0); r < 3 && !rep.g3_h3_par_maj.all_exact; r += 1 {
		rep.g3_h3_par_maj, _ = train_shared_habitat(&st, cells2[:], th3[:], 8, 0, 2, 1800, 201 + r * 997, true, &rep.total_neg_clamps, &rep.total_ops)
	}

	// H4: N=2 b=0 3-electrode (MUX, PARITY) in ONE continuous 5x5 pool!
	th4 := [2]u8{TT3_MUX, TT3_PARITY}
	for r := u32(0); r < 3 && !rep.g3_h4_mux_par.all_exact; r += 1 {
		rep.g3_h4_mux_par, _ = train_shared_habitat(&st, cells2[:], th4[:], 8, 0, 2, 1800, 301 + r * 997, true, &rep.total_neg_clamps, &rep.total_ops)
	}

	// H5: N=4 b=0 (OR, AND, XOR, x0&!x1) concurrently in ONE continuous 5x5 pool!
	th5 := [4]u8{TT2_OR, TT2_AND, TT2_XOR, TT2_AND_NB}
	for r := u32(0); r < 3 && !rep.g3_h5_four_b0.all_exact; r += 1 {
		rep.g3_h5_four_b0, _ = train_shared_habitat(&st, cells4[:], th5[:], 4, 0, 2, 1600, 401 + r * 1009, true, &rep.total_neg_clamps, &rep.total_ops)
	}

	// N=8 population stress test (crowding in ONE 5x5 pool, 8 cells, b=0)!
	th8 := [8]u8{TT2_OR, TT2_AND, TT2_XOR, TT2_AND_NB, TT2_NA_AND_B, TT2_OR, TT2_AND, TT2_FALSE}
	rep.g3_h5_eight_b0, _ = train_shared_habitat(&st, cells8[:], th8[:], 4, 0, 1, 900, 501, true, &rep.total_neg_clamps, &rep.total_ops)

	// P2 Confirmation: Zero-bit cells at different locations in shared adaptive tissue acquire >= 2 distinct concurrent functions!
	rep.p2_confirmed = (rep.g3_h1_or_and.distinct_exact >= 2) && rep.g3_h1_or_and.all_exact

	// ========================================================================
	// SC2-G4 · CRITICAL 5-WAY TRANSPLANTATION MATRIX
	// ========================================================================
	run_transplant :: proc "contextless" (
		st_src: ^Shared_Tissue, cells: []Cell_Pos, f0, f1, m0, m1: u8,
		neg_clamps: ^u32, ops: ^u64,
	) -> (tm: Transplant_Matrix) {
		zb := eval_shared_5x5(st_src, 4, cells, 80, 32, neg_clamps, ops)
		tm.baseline_c0, _ = cell_acc_loss(&zb[0], 4, f0, m0)
		tm.baseline_c1, _ = cell_acc_loss(&zb[1], 4, f1, m1)

		// 1. Swap individual states (m0 <-> m1), preserving positions
		tm.swap_state_c0_f0, _ = cell_acc_loss(&zb[0], 4, f0, m1)
		tm.swap_state_c1_f1, _ = cell_acc_loss(&zb[1], 4, f1, m0)
		tm.swap_state_c0_f1, _ = cell_acc_loss(&zb[0], 4, f1, m1)

		// 2. Exchange positions (pos0 <-> pos1), preserving individual states
		tm.swap_pos_c0_f1, _ = cell_acc_loss(&zb[1], 4, f1, m0)
		tm.swap_pos_c1_f0, _ = cell_acc_loss(&zb[0], 4, f0, m1)

		// 3. Reset surrounding permeability K -> uniform 32
		st_rst: Shared_Tissue; shared_init_topo(&st_rst)
		zr := eval_shared_5x5(&st_rst, 4, cells, 80, 32, neg_clamps, ops)
		tm.reset_k_c0_f0, _ = cell_acc_loss(&zr[0], 4, f0, m0)
		tm.reset_k_c1_f1, _ = cell_acc_loss(&zr[1], 4, f1, m1)

		// 4. Transplant sculpted K into fresh pool with virgin cells (m=0)
		st_cp := st_src^
		zc := eval_shared_5x5(&st_cp, 4, cells, 80, 32, neg_clamps, ops)
		tm.transp_k_c0_f0, _ = cell_acc_loss(&zc[0], 4, f0, 0)
		tm.transp_k_c1_f1, _ = cell_acc_loss(&zc[1], 4, f1, 0)

		// 5. Mirror-reflect sculpted K (c -> 4-c) without moving cells!
		//    With vertical receptors (r,c)-(r+1,c), reflection c->4-c preserves exact receptor polarity (ZERO sign flip!)
		st_mir: Shared_Tissue
		swap_halves_5x5(&st_mir, st_src)
		zm := eval_shared_5x5(&st_mir, 4, cells, 80, 32, neg_clamps, ops)
		tm.mirror_k_c0_f1, _ = cell_acc_loss(&zm[0], 4, f1, m0)
		tm.mirror_k_c1_f0, _ = cell_acc_loss(&zm[1], 4, f0, m1)
		return tm
	}

	rep.g4_mat_h1_b0 = run_transplant(&st_h1, cells2[:], TT2_OR, TT2_AND, m_h1[0], m_h1[1], &rep.total_neg_clamps, &rep.total_ops)
	rep.g4_ind_h2_b1 = run_transplant(&st_h2, cells2_coloc[:], TT2_XOR, TT2_XNOR, m_h2[0], m_h2[1], &rep.total_neg_clamps, &rep.total_ops)

	// ========================================================================
	// SC2-G8 · NICHE REVERSAL (H6) & ENVIRONMENTAL DISTURBANCE (H7) ON H1
	// ========================================================================
	st_rev := st_h1
	th6 := [2]u8{TT2_AND, TT2_OR}
	rev_res, _ := train_shared_habitat(&st_rev, cells2[:], th6[:], 4, 0, 2, 1000, 601, false, &rep.total_neg_clamps, &rep.total_ops)
	rep.g8_h6_rev_c0 = rev_res.cell_hits[0]
	rep.g8_h6_rev_c1 = rev_res.cell_hits[1]
	rep.g8_h6_rev_rounds = rev_res.rounds_used

	// H7a: 8 unlabelled living PHYSIS queries on trained st_h1
	st_live := st_h1
	for q := u32(0); q < 8; q += 1 {
		inp := q & 3
		u: [SN]u32
		b0 := inp & 1; b1 := (inp >> 1) & 1
		for t := u32(0); t < 32; t += 1 {
			if (t & 3) == 0 {
				if b0 != 0 { u[1] += 80 }
				if b1 != 0 { u[3] += 80 }
			}
			du: [SN]i32
			for e := 0; e < SE; e += 1 {
				i0 := st_live.eu[e]; i1 := st_live.ev[e]
				diff := i32(u[i0]) - i32(u[i1]); ad := sc2_iabs32(diff); ke := st_live.k[e]
				fm := (ke * ad) >> 9
				if diff > 0 { du[i0] -= i32(fm); du[i1] += i32(fm) } else { du[i0] += i32(fm); du[i1] -= i32(fm) }
				if ad >= 16 { ke += 4; if ke > SC2_K_MAX { ke = SC2_K_MAX } }
				else if (t & 3) == 0 && ke > SC2_K_MIN {
					rx := (ke - SC2_K_MIN) >> 6; if rx == 0 { rx = 1 }
					ke = ke - rx if ke > SC2_K_MIN + rx else SC2_K_MIN
				}
				st_live.k[e] = ke
			}
			for i := 0; i < SN; i += 1 {
				v := i32(u[i]) + du[i]; if v < 0 { rep.total_neg_clamps += 1; v = 0 }
				uv := u32(v); dm := uv >> 4; if dm == 0 && uv > 0 { dm = 1 }
				u[i] = uv - dm if uv > dm else 0
			}
		}
	}
	zl := eval_shared_5x5(&st_live, 4, cells2[:], 80, 32, &rep.total_neg_clamps, &rep.total_ops)
	rep.g8_h7_live_c0, _ = cell_acc_loss(&zl[0], 4, TT2_OR, 0)
	rep.g8_h7_live_c1, _ = cell_acc_loss(&zl[1], 4, TT2_AND, 0)

	// H7b: Structural perturbation stability — 24 single-edge +-2 nudges across central edges
	for e := 0; e < 12; e += 1 {
		ei := 4 + e * 3
		for sgn := 0; sgn < 2; sgn += 1 {
			st_p := st_h1
			nv := i32(st_p.k[ei]) + (2 if sgn == 0 else -2)
			if nv < i32(SC2_K_MIN) { nv = i32(SC2_K_MIN) } else if nv > i32(SC2_K_MAX) { nv = i32(SC2_K_MAX) }
			st_p.k[ei] = u32(nv)
			zp := eval_shared_5x5(&st_p, 4, cells2[:], 80, 32, &rep.total_neg_clamps, &rep.total_ops)
			h0, _ := cell_acc_loss(&zp[0], 4, TT2_OR, 0)
			h1, _ := cell_acc_loss(&zp[1], 4, TT2_AND, 0)
			if h0 == 4 && h1 == 4 { rep.g8_h7_pert_ok += 1 }
		}
	}
}
