// 2-Level Conservative Boundary Trees & Closed-Loop ATTENTION -> BOUNDARY Integration.
// Fixed-size stack-allocated 7-node binary tree: zero heap allocations, zero floats, zero div.
package bnd_law

best_single_law_on_subset :: proc "contextless" (
	laws: []Law_Atom,
	xs0, xs1: []i32, ctxs: []u8, ys: []i32,
	idxs: []int,
) -> (best_k: int, best_err: i64) {
	best_err = i64(1) << 60
	for k in 0 ..< len(laws) {
		err: i64 = 0
		for i in idxs {
			err += i64(iabs32(ys[i] - eval_law(laws[k], xs0[i], xs1[i], ctxs[i])))
		}
		if err < best_err {
			best_err = err
			best_k = k
		}
	}
	return best_k, best_err
}

@(private)
tree_mdl_cost :: #force_inline proc "contextless" (tr: ^Bnd_Tree_2L) -> i64 {
	cost: i64 = 0
	for i in 0 ..< TREE_CAP {
		if tr.nodes[i].active && !tr.nodes[i].is_leaf {
			cost += MDL_BND[tr.nodes[i].bnd.grammar]
		}
	}
	return cost
}

@(private)
tree_error_on_subset :: proc "contextless" (
	tr: ^Bnd_Tree_2L, laws: []Law_Atom,
	xs0, xs1: []i32, ctxs: []u8, ys: []i32,
	idxs: []int,
) -> (err: i64) {
	for i in idxs {
		err += i64(iabs32(ys[i] - eval_tree_2level(tr, laws, i32(i), xs0[i], xs1[i], ctxs[i])))
	}
	return err
}

// Place a subtree built in `child` (rooted at 0) into parent `dst` at slot `base` (1 or 2).
@(private)
embed_child_at :: #force_inline proc "contextless" (dst: ^Bnd_Tree_2L, child: ^Bnd_Tree_2L, base: int) {
	dst.nodes[base] = child.nodes[0]
	if !child.nodes[0].is_leaf {
		// Copy child's left (1) -> (base*2+1) and right (2) -> (base*2+2)
		l_idx := (base << 1) + 1
		r_idx := (base << 1) + 2
		if l_idx < TREE_CAP { dst.nodes[l_idx] = child.nodes[1] }
		if r_idx < TREE_CAP { dst.nodes[r_idx] = child.nodes[2] }
	}
}

@(private)
make_leaf_tree :: #force_inline proc "contextless" (k: u8) -> (tr: Bnd_Tree_2L) {
	tr.nodes[0] = {active = true, is_leaf = true, law_idx = k}
	tr.depth = 0
	return tr
}

@(private)
partition_subset :: proc "contextless" (
	bnd: Bnd_Atom,
	xs0, xs1: []i32, ctxs: []u8,
	src: []int,
	out_L, out_R: []int,
) -> (nL, nR: int) {
	for i in src {
		if eval_boundary_signed_dist(bnd, i32(i), xs0[i], xs1[i], ctxs[i]) < 0 {
			out_L[nL] = i; nL += 1
		} else {
			out_R[nR] = i; nR += 1
		}
	}
	return nL, nR
}

@(private)
build_tree_rec :: proc "contextless" (
	laws: []Law_Atom,
	xs0, xs1: []i32, ctxs: []u8, ys: []i32,
	sub_A, sub_B: []int,
	depth: int,
) -> Bnd_Tree_2L {
	k_base, _ := best_single_law_on_subset(laws, xs0, xs1, ctxs, ys, sub_A)
	err_base_B: i64 = 0
	for i in sub_B {
		err_base_B += i64(iabs32(ys[i] - eval_law(laws[k_base], xs0[i], xs1[i], ctxs[i])))
	}
	leaf_tree := make_leaf_tree(u8(k_base))
	if depth <= 0 || err_base_B == 0 || len(sub_A) < 12 || len(sub_B) < 12 {
		return leaf_tree
	}

	n_laws := len(laws)
	n_all := len(ys)

	// Collect candidate root splits: O(K) One-vs-Rest (n_laws >= 3) + 1-vs-1 pairs
	Root_Cand :: struct { bnd: Bnd_Atom, ka: u8, kb: u8 }
	MAX_CANDS :: 160
	cands: [MAX_CANDS]Root_Cand
	n_cands := 0
	delta: [MAX_N]i32

	if n_laws >= 3 {
		for k_pure in 0 ..< n_laws {
			compute_ovr_diff_adv(laws, k_pure, xs0, xs1, ctxs, ys, delta[:n_all])
			r := discover_boundary_from_delta(delta[:n_all], xs0, xs1, ctxs, sub_A, sub_B, true)
			if r.found && n_cands < MAX_CANDS {
				k_other := 0 if k_pure != 0 else 1
				cands[n_cands] = {r.bnd, u8(k_other), u8(k_pure)}
				n_cands += 1
			}
		}
	}
	for ka in 0 ..< n_laws {
		for kb in ka + 1 ..< n_laws {
			compute_diff_adv(laws[ka], laws[kb], xs0, xs1, ctxs, ys, delta[:n_all])
			r := discover_boundary_from_delta(delta[:n_all], xs0, xs1, ctxs, sub_A, sub_B, true)
			if r.found && n_cands < MAX_CANDS {
				cands[n_cands] = {r.bnd, u8(ka), u8(kb)}
				n_cands += 1
			}
		}
	}

	best_found := false
	best_tree: Bnd_Tree_2L
	best_errB := err_base_B
	best_mdl: i64 = i64(1) << 60

	al_buf: [MAX_N]int; ar_buf: [MAX_N]int
	bl_buf: [MAX_N]int; br_buf: [MAX_N]int

	for ci in 0 ..< n_cands {
		cc := cands[ci]
		nAL, nAR := partition_subset(cc.bnd, xs0, xs1, ctxs, sub_A, al_buf[:], ar_buf[:])
		nBL, nBR := partition_subset(cc.bnd, xs0, xs1, ctxs, sub_B, bl_buf[:], br_buf[:])

		left_c := build_tree_rec(laws, xs0, xs1, ctxs, ys, al_buf[:nAL], bl_buf[:nBL], depth - 1) if (depth > 1 && nAL >= 12 && nBL >= 12) else make_leaf_tree(cc.ka)
		right_c := build_tree_rec(laws, xs0, xs1, ctxs, ys, ar_buf[:nAR], br_buf[:nBR], depth - 1) if (depth > 1 && nAR >= 12 && nBR >= 12) else make_leaf_tree(cc.kb)

		cand_tr: Bnd_Tree_2L
		cand_tr.nodes[0] = {active = true, is_leaf = false, bnd = cc.bnd}
		embed_child_at(&cand_tr, &left_c, 1)
		embed_child_at(&cand_tr, &right_c, 2)
		d_sub := max(left_c.depth, right_c.depth)
		cand_tr.depth = d_sub + 1

		err_tr := tree_error_on_subset(&cand_tr, laws, xs0, xs1, ctxs, ys, sub_B)
		mdl_c := tree_mdl_cost(&cand_tr)
		if (err_tr << 2) < (err_base_B * 3) {
			if !best_found || err_tr < best_errB || (err_tr == best_errB && mdl_c < best_mdl) {
				best_found = true
				best_tree = cand_tr
				best_errB = err_tr
				best_mdl = mdl_c
			}
		}
	}

	// Depth-2 Axis-Root Lookahead for Symmetric 2D Sign-XOR (`(x0>=0) ^ (x1>=0)`):
	// Commits ONLY if both child halves pass strict 1-level holdout certification AND
	// cut holdout L1 by > 50% over base leaf while strictly beating any greedy node!
	if depth >= 2 && n_laws == 2 && (!best_found || best_errB > 0) {
		roots := [2]Bnd_Atom{
			{grammar = BND_B0_AXIS, flag = 0, p0 = 0, theta = 0},
			{grammar = BND_B0_AXIS, flag = 0, p0 = 1, theta = 0},
		}
		for rb in roots {
			nAL, nAR := partition_subset(rb, xs0, xs1, ctxs, sub_A, al_buf[:], ar_buf[:])
			nBL, nBR := partition_subset(rb, xs0, xs1, ctxs, sub_B, bl_buf[:], br_buf[:])
			rL := discover_boundary_1level(laws[0], laws[1], xs0, xs1, ctxs, ys, al_buf[:nAL], bl_buf[:nBL], false)
			rR := discover_boundary_1level(laws[0], laws[1], xs0, xs1, ctxs, ys, ar_buf[:nAR], br_buf[:nBR], false)
			if rL.found && rR.found {
				cand_tr: Bnd_Tree_2L
				cand_tr.nodes[0] = {active = true, is_leaf = false, bnd = rb}
				cand_tr.nodes[1] = {active = true, is_leaf = false, bnd = rL.bnd}
				cand_tr.nodes[2] = {active = true, is_leaf = false, bnd = rR.bnd}
				cand_tr.nodes[3] = {active = true, is_leaf = true, law_idx = 0}
				cand_tr.nodes[4] = {active = true, is_leaf = true, law_idx = 1}
				cand_tr.nodes[5] = {active = true, is_leaf = true, law_idx = 0}
				cand_tr.nodes[6] = {active = true, is_leaf = true, law_idx = 1}
				cand_tr.depth = 2
				eB := tree_error_on_subset(&cand_tr, laws, xs0, xs1, ctxs, ys, sub_B)
				if (eB << 1) < err_base_B && (!best_found || eB < best_errB) {
					best_found = true
					best_tree = cand_tr
					best_errB = eB
				}
			}
		}
	}

	if best_found { return best_tree }
	return leaf_tree
}

Tree_Result :: struct {
	tree:    Bnd_Tree_2L,
	rem_l1:  i64,
	status:  Status,
}

discover_boundary_tree_2level :: proc "contextless" (
	laws: []Law_Atom,
	xs0, xs1: []i32, ctxs: []u8, ys: []i32,
	idx_A, idx_B: []int,
	max_depth: int,
	resid_out: []i32,
) -> (res: Tree_Result) {
	res.tree = build_tree_rec(laws, xs0, xs1, ctxs, ys, idx_A, idx_B, max_depth)
	n := len(ys)
	for i in 0 ..< n {
		e := ys[i] - eval_tree_2level(&res.tree, laws, i32(i), xs0[i], xs1[i], ctxs[i])
		resid_out[i] = e
		res.rem_l1 += i64(iabs32(e))
	}
	if res.tree.nodes[0].is_leaf {
		res.status = .NO_SPLIT_GLOBAL_A
	} else if res.rem_l1 == 0 {
		res.status = .TREE_2LEVEL_EXACT
	} else {
		res.status = .BOUNDARY_PARTIAL
	}
	return res
}

Closed_Loop_Result :: struct {
	pair:     [2]int,
	top_hits: [2]int,
	found:    bool,
	bnd:      Bnd_Atom,
	rem_l1:   i64,
	drift:    int,
}

// Closed-loop ATTENTION -> BOUNDARY runner on a 16-law bank:
//   1) Ranks exact matches `pred == y` on idx_A to find top-2 partial-region rivals.
//   2) Hands the contested pair to discover_boundary_1level.
run_closed_loop_16bank :: proc "contextless" (
	bank: []Law_Atom,
	xs0, xs1: []i32, ctxs: []u8, ys: []i32,
	idx_A, idx_B: []int,
	resid_out: []i32,
) -> (res: Closed_Loop_Result) {
	nb := len(bank)
	best0, best1 := -1, -1
	hit0, hit1 := -1, -1
	for m in 0 ..< nb {
		h := 0
		for i in idx_A {
			if eval_law(bank[m], xs0[i], xs1[i], ctxs[i]) == ys[i] { h += 1 }
		}
		if h > hit0 {
			hit1 = hit0; best1 = best0
			hit0 = h; best0 = m
		} else if h > hit1 {
			hit1 = h; best1 = m
		}
	}
	// Canonical ascending pair order
	if best0 > best1 {
		best0, best1 = best1, best0
		hit0, hit1 = hit1, hit0
	}
	res.pair = {best0, best1}
	res.top_hits = {hit0, hit1}
	d := discover_boundary_1level(bank[best0], bank[best1], xs0, xs1, ctxs, ys, idx_A, idx_B, true)
	res.found = d.found
	res.bnd = d.bnd
	n := len(ys)
	for i in 0 ..< n {
		p := eval_partitioned(bank[best0], bank[best1], d.bnd, i32(i), xs0[i], xs1[i], ctxs[i])
		e := ys[i] - p
		resid_out[i] = e
		res.rem_l1 += i64(iabs32(e))
		if p + e != ys[i] { res.drift += 1 }
	}
	return res
}
