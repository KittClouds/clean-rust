package docalc

import "base:intrinsics"

DCL_MASK64 :: u64(0xFFFF_FFFF_FFFF_FFFF)
DCL_MAX_NODES :: 16

@(rodata)
DCL_HALF_MASKS := [6]u64{
	0x5555_5555_5555_5555,
	0x3333_3333_3333_3333,
	0x0F0F_0F0F_0F0F_0F0F,
	0x00FF_00FF_00FF_00FF,
	0x0000_FFFF_0000_FFFF,
	0x0000_0000_FFFF_FFFF,
}

DCL_ANF_MASKS :: [6]u64{
	0xAAAA_AAAA_AAAA_AAAA,
	0xCCCC_CCCC_CCCC_CCCC,
	0xF0F0_F0F0_F0F0_F0F0,
	0xFF00_FF00_FF00_FF00,
	0xFFFF_0000_FFFF_0000,
	0xFFFF_FFFF_0000_0000,
}

// ---------------------------------------------------------------------------
// Boolean differential & flip-set kernels (0 floats, 0 div/mod!)
// ---------------------------------------------------------------------------
pins6_deriv1_mask :: #force_inline proc "contextless" (lut64: u64, k: uint) -> u64 {
	return ((lut64 >> (u64(1) << k)) ~ lut64) & DCL_HALF_MASKS[k]
}

pins6_banzhaf_inf :: #force_inline proc "contextless" (lut64: u64, k: uint) -> u32 {
	return u32(intrinsics.count_ones(pins6_deriv1_mask(lut64, k)))
}

// BUG 1 REPRO (draft omitted i == j guard, leaking Banzhaf(i)!)
pins6_volterra_2nd_buggy :: #force_inline proc "contextless" (lut64: u64, i, j: uint) -> u32 {
	d1 := pins6_deriv1_mask(lut64, i)
	d2 := ((d1 >> (u64(1) << j)) ~ d1) & DCL_HALF_MASKS[j]
	return u32(intrinsics.count_ones(d2))
}

// FIXED: exact 2nd-order Spatial Volterra D_i D_j f in [0..16] (D_i D_i f == 0 exact!)
pins6_volterra_2nd :: #force_inline proc "contextless" (lut64: u64, i, j: uint) -> u32 {
	if i == j { return 0 }
	d1 := pins6_deriv1_mask(lut64, i)
	d2 := ((d1 >> (u64(1) << j)) ~ d1) & DCL_HALF_MASKS[j]
	return u32(intrinsics.count_ones(d2))
}

// Exact GF(2) Mobius transform (truth table -> Algebraic Normal Form coefficients in 6 ops!)
pins6_to_anf :: #force_inline proc "contextless" (lut64: u64) -> u64 {
	a := lut64
	a ~= (a << 1)  & DCL_ANF_MASKS[0]
	a ~= (a << 2)  & DCL_ANF_MASKS[1]
	a ~= (a << 4)  & DCL_ANF_MASKS[2]
	a ~= (a << 8)  & DCL_ANF_MASKS[3]
	a ~= (a << 16) & DCL_ANF_MASKS[4]
	a ~= (a << 32) & DCL_ANF_MASKS[5]
	return a
}

// Scalar 64-world PINS6 evaluator (baseline reference)
pins6_eval_64worlds :: proc "contextless" (lut64: u64, pins: [6]u64) -> u64 {
	out: u64 = 0
	p0, p1, p2, p3, p4, p5 := pins[0], pins[1], pins[2], pins[3], pins[4], pins[5]
	for w in u64(0) ..< 64 {
		idx := ((p0 >> w) & 1) |
			(((p1 >> w) & 1) << 1) |
			(((p2 >> w) & 1) << 2) |
			(((p3 >> w) & 1) << 3) |
			(((p4 >> w) & 1) << 4) |
			(((p5 >> w) & 1) << 5)
		out |= ((lut64 >> idx) & 1) << w
	}
	return out
}

// FRONTIER A: Branchless 63-mux Shannon cofactor tree (ALL 64 worlds simultaneously, zero loop!)
pins6_eval_64worlds_shannon :: proc "contextless" (lut64: u64, pins: [6]u64) -> u64 {
	p0, p1, p2, p3, p4, p5 := pins[0], pins[1], pins[2], pins[3], pins[4], pins[5]
	l0: [32]u64
	for i in u64(0) ..< 32 {
		lo := u64(0) - ((lut64 >> (i << 1)) & 1)
		hi := u64(0) - ((lut64 >> ((i << 1) | 1)) & 1)
		l0[i] = lo ~ (p0 & (hi ~ lo))
	}
	l1: [16]u64
	for i in 0 ..< 16 {
		lo := l0[i << 1]; hi := l0[(i << 1) | 1]
		l1[i] = lo ~ (p1 & (hi ~ lo))
	}
	l2: [8]u64
	for i in 0 ..< 8 {
		lo := l1[i << 1]; hi := l1[(i << 1) | 1]
		l2[i] = lo ~ (p2 & (hi ~ lo))
	}
	l3: [4]u64
	for i in 0 ..< 4 {
		lo := l2[i << 1]; hi := l2[(i << 1) | 1]
		l3[i] = lo ~ (p3 & (hi ~ lo))
	}
	l4_0 := l3[0] ~ (p4 & (l3[1] ~ l3[0]))
	l4_1 := l3[2] ~ (p4 & (l3[3] ~ l3[2]))
	return l4_0 ~ (p5 & (l4_1 ~ l4_0))
}

// FRONTIER B: Sparse ANF (Zhegalkin) 64-world evaluator — blazing fast on causal gates (XOR/AND/OR/MUX/ID)!
pins6_eval_64worlds_anf :: proc "contextless" (anf: u64, pins: [6]u64) -> u64 {
	m := anf
	out: u64 = 0
	p0, p1, p2, p3, p4, p5 := pins[0], pins[1], pins[2], pins[3], pins[4], pins[5]
	for m != 0 {
		idx := uint(intrinsics.count_trailing_zeros(m))
		m &= m - 1
		term := DCL_MASK64
		if (idx & 1)  != 0 { term &= p0 }
		if (idx & 2)  != 0 { term &= p1 }
		if (idx & 4)  != 0 { term &= p2 }
		if (idx & 8)  != 0 { term &= p3 }
		if (idx & 16) != 0 { term &= p4 }
		if (idx & 32) != 0 { term &= p5 }
		out ~= term
	}
	return out
}

// BUG 2 REPRO (draft only searched |S| <= 2, misclassifying 3..6-way overdetermination as constant!)
pins6_minimal_flip_set_buggy :: proc "contextless" (lut64: u64, x_addr: uint) -> (card: u32, count: u32, first_mask: u8) {
	y0 := (lut64 >> x_addr) & 1
	for k in uint(0) ..< 6 {
		if ((lut64 >> (x_addr ~ (uint(1) << k))) & 1) != y0 {
			if count == 0 { first_mask = u8(uint(1) << k) }
			count += 1
		}
	}
	if count > 0 { return 1, count, first_mask }
	for i in uint(0) ..< 6 {
		for j in (i + 1) ..< 6 {
			m := (uint(1) << i) | (uint(1) << j)
			if ((lut64 >> (x_addr ~ m)) & 1) != y0 {
				if count == 0 { first_mask = u8(m) }
				count += 1
			}
		}
	}
	if count > 0 { return 2, count, first_mask }
	return 0, 0, 0
}

// FIXED: exact minimal flip set across ALL |S| in 1..6 (returns card, witness_count, first_mask)
pins6_minimal_flip_set_exact :: proc "contextless" (lut64: u64, x_addr: uint) -> (card: u32, count: u32, first_mask: u8) {
	y0 := (lut64 >> x_addr) & 1
	min_c: u32 = 7
	for addr in uint(0) ..< 64 {
		if ((lut64 >> addr) & 1) != y0 {
			diff := addr ~ x_addr
			c := u32(intrinsics.count_ones(diff))
			if c < min_c {
				min_c = c
				count = 1
				first_mask = u8(diff)
			} else if c == min_c {
				count += 1
			}
		}
	}
	if min_c == 7 { return 0, 0, 0 }
	return min_c, count, first_mask
}

// FRONTIER C: XOR-diff mask -> early-exit exact Hamming-shell minimal flip set (zero work on constant LUTs!)
pins6_minimal_flip_set_shell :: proc "contextless" (lut64: u64, x_addr: uint) -> (card: u32, count: u32, first_mask: u8) {
	y0 := (lut64 >> x_addr) & 1
	diff_l := lut64 ~ (u64(0) - y0)
	if diff_l == 0 { return 0, 0, 0 }
	m := diff_l
	min_c: u32 = 7
	for m != 0 {
		addr := uint(intrinsics.count_trailing_zeros(m))
		m &= m - 1
		d := addr ~ x_addr
		c := u32(intrinsics.count_ones(d))
		if c < min_c {
			min_c = c
			count = 1
			first_mask = u8(d)
		} else if c == min_c {
			count += 1
		}
	}
	return min_c, count, first_mask
}

// ---------------------------------------------------------------------------
// 64-world Pearl DAG mutilation (root + endogenous + per-world clamps)
// ---------------------------------------------------------------------------
// BUG 3 REPRO: silently ignores clamp_mask bits on exogenous roots (nid < n_ex)!
dag_eval_mutilate_buggy :: proc "contextless" (exog: []u64, gates: []Dcl_Gate_16, clamp_mask: u64, clamp_vals: []u64, out_vals: []u64) {
	n_ex := len(exog)
	for i in 0 ..< n_ex { out_vals[i] = exog[i] }
	for gi in 0 ..< len(gates) {
		nid := n_ex + gi
		if ((clamp_mask >> uint(nid)) & 1) != 0 {
			out_vals[nid] = clamp_vals[nid]
		} else {
			g := gates[gi]
			pins := [6]u64{out_vals[g.srcs[0]], out_vals[g.srcs[1]], out_vals[g.srcs[2]], out_vals[g.srcs[3]], out_vals[g.srcs[4]], out_vals[g.srcs[5]]}
			out_vals[nid] = pins6_eval_64worlds(g.lut, pins)
		}
	}
}

// FIXED: supports exogenous roots, endogenous gates, AND arbitrary per-world u64 clamps (Rung-3 NDE/NIE)!
dag_eval_mutilate :: proc "contextless" (exog: []u64, gates: []Dcl_Gate_16, clamp_mask: u64, clamp_vals: []u64, out_vals: []u64) {
	n_ex := len(exog)
	for i in 0 ..< n_ex {
		if ((clamp_mask >> uint(i)) & 1) != 0 {
			out_vals[i] = clamp_vals[i]
		} else {
			out_vals[i] = exog[i]
		}
	}
	for gi in 0 ..< len(gates) {
		nid := n_ex + gi
		if ((clamp_mask >> uint(nid)) & 1) != 0 {
			out_vals[nid] = clamp_vals[nid]
		} else {
			g := gates[gi]
			pins := [6]u64{out_vals[g.srcs[0]], out_vals[g.srcs[1]], out_vals[g.srcs[2]], out_vals[g.srcs[3]], out_vals[g.srcs[4]], out_vals[g.srcs[5]]}
			out_vals[nid] = pins6_eval_64worlds(g.lut, pins)
		}
	}
}

// Fast ANF-backed DAG evaluator (uses precomputed ANF stored in gate.lut!)
dag_eval_mutilate_anf :: proc "contextless" (exog: []u64, anf_gates: []Dcl_Gate_16, clamp_mask: u64, clamp_vals: []u64, out_vals: []u64) {
	n_ex := len(exog)
	for i in 0 ..< n_ex {
		if ((clamp_mask >> uint(i)) & 1) != 0 {
			out_vals[i] = clamp_vals[i]
		} else {
			out_vals[i] = exog[i]
		}
	}
	for gi in 0 ..< len(anf_gates) {
		nid := n_ex + gi
		if ((clamp_mask >> uint(nid)) & 1) != 0 {
			out_vals[nid] = clamp_vals[nid]
		} else {
			g := anf_gates[gi]
			pins := [6]u64{out_vals[g.srcs[0]], out_vals[g.srcs[1]], out_vals[g.srcs[2]], out_vals[g.srcs[3]], out_vals[g.srcs[4]], out_vals[g.srcs[5]]}
			out_vals[nid] = pins6_eval_64worlds_anf(g.lut, pins)
		}
	}
}

// ---------------------------------------------------------------------------
// CUT guard (canonicalized vs unmasked dirty-bit bug!)
// ---------------------------------------------------------------------------
cut_join_world_guard_buggy :: #force_inline proc "contextless" (a, b: Dcl_Cut_Guard_16) -> (ok: bool, out: Dcl_Cut_Guard_16) {
	overlap := a.mask & b.mask
	if ((a.val ~ b.val) & overlap) != 0 { return false, Dcl_Cut_Guard_16{} }
	return true, Dcl_Cut_Guard_16{mask = a.mask | b.mask, val = a.val | b.val}
}

cut_join_world_guard :: #force_inline proc "contextless" (a, b: Dcl_Cut_Guard_16) -> (ok: bool, out: Dcl_Cut_Guard_16) {
	va := a.val & a.mask
	vb := b.val & b.mask
	overlap := a.mask & b.mask
	if ((va ~ vb) & overlap) != 0 { return false, Dcl_Cut_Guard_16{} }
	return true, Dcl_Cut_Guard_16{mask = a.mask | b.mask, val = va | vb}
}

// ---------------------------------------------------------------------------
// Counterfactual abduction, Balke-Pearl bounds & Narcissus dream firewall
// ---------------------------------------------------------------------------
abduct_and_pn_ps :: #force_inline proc "contextless" (x_act, y_act, y_c0, y_c1: u64) -> (pn_n, pn_d, ps_n, ps_d: u32) {
	adm_11 := x_act & y_act
	adm_00 := (~x_act) & (~y_act)
	return u32(intrinsics.count_ones(adm_11 & (~y_c0))),
		u32(intrinsics.count_ones(adm_11)),
		u32(intrinsics.count_ones(adm_00 & y_c1)),
		u32(intrinsics.count_ones(adm_00))
}

// Exact zero-division cross-multiplied interval bounds across compatible SCM committee
balke_pearl_committee_pn_bounds :: proc "contextless" (
	exog: []u64,
	committee: [][]Dcl_Gate_16,
	active_mask: u64,
	x_node, y_node: int,
) -> (min_n, min_d, max_n, max_d: u32, ok: bool) {
	min_n = 1; min_d = 1; max_n = 0; max_d = 1
	act: [DCL_MAX_NODES]u64
	y0v: [DCL_MAX_NODES]u64
	y1v: [DCL_MAX_NODES]u64
	c0:  [DCL_MAX_NODES]u64
	c1:  [DCL_MAX_NODES]u64
	c1[x_node] = DCL_MASK64
	cm := u64(1) << uint(x_node)
	first := true
	for ci in 0 ..< len(committee) {
		if ((active_mask >> uint(ci)) & 1) == 0 { continue }
		gates := committee[ci]
		n_tot := len(exog) + len(gates)
		dag_eval_mutilate(exog, gates, 0,  c0[:n_tot], act[:n_tot])
		dag_eval_mutilate(exog, gates, cm, c0[:n_tot], y0v[:n_tot])
		dag_eval_mutilate(exog, gates, cm, c1[:n_tot], y1v[:n_tot])
		pn_n, pn_d, _, _ := abduct_and_pn_ps(act[x_node], act[y_node], y0v[y_node], y1v[y_node])
		if pn_d == 0 { continue }
		if first {
			min_n = pn_n; min_d = pn_d
			max_n = pn_n; max_d = pn_d
			first = false
		} else {
			if u64(pn_n) * u64(min_d) < u64(min_n) * u64(pn_d) { min_n = pn_n; min_d = pn_d }
			if u64(pn_n) * u64(max_d) > u64(max_n) * u64(pn_d) { max_n = pn_n; max_d = pn_d }
		}
	}
	return min_n, min_d, max_n, max_d, !first
}

// Typed Narcissus dream firewall with transitive parent-taint propagation!
dream_firewall_admit :: proc "contextless" (fw: ^Dcl_Firewall, kind: Dcl_Witness_Kind, root_id: u64, parent_tainted: bool) -> (n_actual: int, dream_props: u64, admitted_actual: bool) {
	if kind == .Dream_Witness || parent_tainted {
		if kind == .Dream_Witness {
			fw.dream_props += 1
		} else {
			fw.tainted_props += 1
		}
		return fw.n_roots, fw.dream_props, false
	}
	for i in 0 ..< fw.n_roots {
		if fw.roots[i] == root_id {
			fw.dup_hits += 1
			return fw.n_roots, fw.dream_props, false
		}
	}
	if fw.n_roots < len(fw.roots) {
		fw.roots[fw.n_roots] = root_id
		fw.taint[fw.n_roots] = false
		fw.n_roots += 1
	}
	return fw.n_roots, fw.dream_props, true
}

// Exact bit-mask causal ancestor computation on arbitrary topological DAG (n_nodes <= 16)
dag_ancestor_masks :: proc "contextless" (n_ex: int, gates: []Dcl_Gate_16, out_anc: []u16) {
	for i in 0 ..< n_ex { out_anc[i] = u16(1) << uint(i) }
	for gi in 0 ..< len(gates) {
		nid := n_ex + gi
		m := u16(1) << uint(nid)
		g := gates[gi]
		for k in 0 ..< 6 {
			m |= out_anc[g.srcs[k]]
		}
		out_anc[nid] = m
	}
}

// Exact backdoor validity check for Z conditioning on X -> Y (checks Z contains NO descendant of X!)
dag_check_backdoor_safe :: proc "contextless" (n_ex: int, gates: []Dcl_Gate_16, x_node: int, z_mask: u16) -> bool {
	anc: [DCL_MAX_NODES]u16
	n_tot := n_ex + len(gates)
	dag_ancestor_masks(n_ex, gates, anc[:n_tot])
	x_bit := u16(1) << uint(x_node)
	for nid in 0 ..< n_tot {
		if ((z_mask >> uint(nid)) & 1) != 0 && (anc[nid] & x_bit) != 0 {
			return false
		}
	}
	return true
}
