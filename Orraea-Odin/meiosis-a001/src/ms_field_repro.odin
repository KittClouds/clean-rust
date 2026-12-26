package meiosis_a001

// ============================================================================
// MEIOSIS-A001 · Typed .FIELD Reproductive Fitting & All 8 Search Controls
// Zero world IDs, zero target formulas, zero floats, zero div/mod.
// Supports arbitrary recursive ancestry Gen-0 -> Gen-1 -> Gen-2 -> Gen-3!
// ============================================================================

import cap "../../cap-frozen/src"
import wv  "../../walshveil/src"
import crd "../../credit/src"

ms_unpack_e :: proc "contextless" (org: ^Ms_Organism, res: ^[MS_N][MS_N]i16) {
	res^ = {}
	for i in 0..<int(org.e.count) {
		k := int(org.e.idx[i])
		res[k >> 4][k & 15] = org.e.val[i]
	}
}

ms_eval_l2_drop :: proc "contextless" (
	res: ^[MS_N][MS_N]i16,
	omg: ^cap.Cap_Omega,
	o: ^Ms_Field_Organ,
	fit_split: int,
	cell_ops: ^u64,
) -> i64 {
	tmp := o^
	tmp.active = true
	tmp.sheltered = false
	drop: i64 = 0
	for a in 0..<MS_N {
		for b in 0..<MS_N {
			if cell_ops != nil { cell_ops^ += 1 }
			if !cap.cap_omega_has(omg, a, b) { continue }
			if fit_split >= 0 && ms_split_half(a, b) != fit_split { continue }
			ev := i64(res[a][b])
			if ev > 12 || ev < -12 { continue }
			pv := i64(ms_organ_eval(&tmp, a, b))
			drop += ev * ev - (ev - pv) * (ev - pv)
		}
	}
	return drop
}

// Fit a Gen-0 primitive carrier given signed integer weight mask `wmask[a][b]` (0 = skip!).
// Supports BOTH unit weights {-1, 0, +1} AND HADAMARD integer weights {-4..+4}!
ms_fit_prim_weighted :: proc "contextless" (
	prim: Ms_Prim,
	res: ^[MS_N][MS_N]i16,
	omg: ^cap.Cap_Omega,
	wmask: ^[MS_N][MS_N]i8,
	fit_split: int,
	out_nd: ^Ms_Field_Node,
	fit_calls: ^u64,
	cell_ops: ^u64,
) -> (ok: bool, spec_nz: u8) {
	if fit_calls != nil { fit_calls^ += 1 }
	out_nd^ = Ms_Field_Node{op = .PRIMITIVE, prim = prim, lhs = 0xFF, rhs = 0xFF}

	switch prim {
	case .RANK1:
		best_l2: i64 = 0
		for seed_row in 0..<MS_N {
			vb_init: u16 = 0
			has_any := false
			for b in 0..<MS_N {
				if cell_ops != nil { cell_ops^ += 1 }
				if !cap.cap_omega_has(omg, seed_row, b) || wmask[seed_row][b] == 0 { continue }
				if fit_split >= 0 && ms_split_half(seed_row, b) != fit_split { continue }
				ev := i32(res[seed_row][b]) * i32(wmask[seed_row][b])
				if ev != 0 { has_any = true }
				if ev >= 0 { vb_init |= u16(1) << uint(b) }
			}
			if !has_any { continue }
			ub: u16 = 0
			vb := vb_init
			for _ in 0..<5 {
				nub: u16 = 0
				for a in 0..<MS_N {
					dot: i64 = 0
					for b in 0..<MS_N {
						if cell_ops != nil { cell_ops^ += 1 }
						if !cap.cap_omega_has(omg, a, b) || wmask[a][b] == 0 { continue }
						if fit_split >= 0 && ms_split_half(a, b) != fit_split { continue }
						if res[a][b] > 12 || res[a][b] < -12 { continue }
						ev := i32(res[a][b]) * i32(wmask[a][b])
						dot += i64(crd.crd_clamp(ev, -12, 12)) * (1 if (vb & (u16(1) << uint(b))) != 0 else -1)
					}
					if dot >= 0 { nub |= u16(1) << uint(a) }
				}
				ub = nub
				nvb: u16 = 0
				for b in 0..<MS_N {
					dot: i64 = 0
					for a in 0..<MS_N {
						if cell_ops != nil { cell_ops^ += 1 }
						if !cap.cap_omega_has(omg, a, b) || wmask[a][b] == 0 { continue }
						if fit_split >= 0 && ms_split_half(a, b) != fit_split { continue }
						if res[a][b] > 12 || res[a][b] < -12 { continue }
						ev := i32(res[a][b]) * i32(wmask[a][b])
						dot += i64(crd.crd_clamp(ev, -12, 12)) * (1 if (ub & (u16(1) << uint(a))) != 0 else -1)
					}
					if dot >= 0 { nvb |= u16(1) << uint(b) }
				}
				vb = nvb
			}
			for sc in i16(1)..=5 {
				f := cap.Cap_Factor{u_bits = ub, v_bits = vb, u_mask = 0xFFFF, v_mask = 0xFFFF, scale = sc}
				drop: i64 = 0
				for a in 0..<MS_N {
					for b in 0..<MS_N {
						if cell_ops != nil { cell_ops^ += 1 }
						if !cap.cap_omega_has(omg, a, b) || wmask[a][b] == 0 { continue }
						if fit_split >= 0 && ms_split_half(a, b) != fit_split { continue }
						ev := i64(res[a][b])
						if ev > 12 || ev < -12 { continue }
						pv := i64(cap.cap_factor_eval(&f, a, b)) * i64(wmask[a][b])
						drop += ev * ev - (ev - pv) * (ev - pv)
					}
				}
				if drop > best_l2 {
					best_l2 = drop
					out_nd.fac = f
					ok = true
				}
			}
		}
		return ok, 0

	case .XOR_DYADIC, .CIRCULANT, .ULTRA_2ADIC:
		nb := 5 if prim == .ULTRA_2ADIC else 16
		vals: [16][64]i16
		cnts: [16]int
		for a in 0..<MS_N {
			for b in 0..<MS_N {
				if cell_ops != nil { cell_ops^ += 1 }
				if !cap.cap_omega_has(omg, a, b) || wmask[a][b] == 0 { continue }
				if fit_split >= 0 && ms_split_half(a, b) != fit_split { continue }
				if res[a][b] > 12 || res[a][b] < -12 { continue }
				bi := ms_node_lut_idx(prim, a, b)
				w := i64(wmask[a][b])
				q: i64
				if w == 1 { q = i64(res[a][b]) }
				else if w == -1 { q = -i64(res[a][b]) }
				else if w > 0 { q = ms_div_round_i64(i64(res[a][b]), w) }
				else { q = -ms_div_round_i64(i64(res[a][b]), -w) }
				if cnts[bi] < 64 {
					vals[bi][cnts[bi]] = i16(crd.crd_clamp(i32(q), -12, 12))
					cnts[bi] += 1
				}
			}
		}
		nz := 0
		spec: [16]i64
		for bi in 0..<nb {
			if cnts[bi] >= 2 {
				out_nd.lut[bi] = ms_trimmed_mean_i8(vals[bi][:cnts[bi]], cell_ops)
				if out_nd.lut[bi] != 0 { nz += 1 }
			}
			spec[bi] = i64(out_nd.lut[bi])
		}
		if prim == .XOR_DYADIC {
			wv.fwht_column(spec[:]) // LIVE walshveil! 4 stages * 16 = 64 ops
			if cell_ops != nil { cell_ops^ += 64 }
			for v in spec { if v != 0 { spec_nz += 1 } }
		}
		return nz > 0, spec_nz
	}
	return false, 0
}

// Fit a single modulator node (GATE_SGN, PROMOTE, or HADAMARD integer LUT!) against `res` given carrier `base`.
ms_update_mod_node :: proc "contextless" (
	nd: ^Ms_Field_Node,
	res: ^[MS_N][MS_N]i16,
	omg: ^cap.Cap_Omega,
	base_eval_fn: ^[MS_N][MS_N]i32,
	fit_split: int,
	mod_calls: ^u64,
	cell_ops: ^u64,
) {
	if mod_calls != nil { mod_calls^ += 1 }
	if nd.prim == .RANK1 {
		ub := nd.mod_u
		vb := nd.mod_v
		for _ in 0..<3 {
			nub: u16 = 0
			for a in 0..<MS_N {
				dot: i64 = 0
				for b in 0..<MS_N {
					if cell_ops != nil { cell_ops^ += 1 }
					if !cap.cap_omega_has(omg, a, b) { continue }
					if fit_split >= 0 && ms_split_half(a, b) != fit_split { continue }
					ev := i64(res[a][b])
					if ev > 12 || ev < -12 { continue }
					pv := i64(base_eval_fn[a][b])
					if pv == 0 { continue }
					sv: i64 = 1 if (vb & (u16(1) << uint(b))) != 0 else -1
					dot += ev * pv * sv
				}
				if dot >= 0 { nub |= u16(1) << uint(a) }
			}
			ub = nub
			nvb: u16 = 0
			for b in 0..<MS_N {
				dot: i64 = 0
				for a in 0..<MS_N {
					if cell_ops != nil { cell_ops^ += 1 }
					if !cap.cap_omega_has(omg, a, b) { continue }
					if fit_split >= 0 && ms_split_half(a, b) != fit_split { continue }
					ev := i64(res[a][b])
					if ev > 12 || ev < -12 { continue }
					pv := i64(base_eval_fn[a][b])
					if pv == 0 { continue }
					su: i64 = 1 if (ub & (u16(1) << uint(a))) != 0 else -1
					dot += ev * pv * su
				}
				if dot >= 0 { nvb |= u16(1) << uint(b) }
			}
			vb = nvb
		}
		nd.mod_u = ub
		nd.mod_v = vb
		if nd.op == .HADAMARD {
			nd.fac = cap.Cap_Factor{u_bits = ub, v_bits = vb, u_mask = 0xFFFF, v_mask = 0xFFFF, scale = 1}
		}
		return
	}

	nb := 5 if nd.prim == .ULTRA_2ADIC else 16
	corr: [16]i64
	p2sum: [16]i64
	for a in 0..<MS_N {
		for b in 0..<MS_N {
			if cell_ops != nil { cell_ops^ += 1 }
			if !cap.cap_omega_has(omg, a, b) { continue }
			if fit_split >= 0 && ms_split_half(a, b) != fit_split { continue }
			ev := i64(res[a][b])
			if ev > 12 || ev < -12 { continue }
			pv := i64(base_eval_fn[a][b])
			if pv == 0 { continue }
			idx := ms_node_lut_idx(nd.prim, a, b)
			corr[idx] += ev * pv
			p2sum[idx] += pv * pv
		}
	}
	if nd.op == .HADAMARD {
		for d in 0..<nb {
			if p2sum[d] > 0 {
				w := ms_div_round_i64(corr[d], p2sum[d])
				nd.lut[d] = i8(crd.crd_clamp(i32(w), -4, 4))
			} else {
				nd.lut[d] = 0
			}
		}
	} else {
		nm: u16 = 0
		for d in 0..<nb {
			if nd.op == .GATE_SGN {
				if corr[d] >= 0 { nm |= u16(1) << uint(d) }
			} else {
				if (corr[d] << 1) >= p2sum[d] { nm |= u16(1) << uint(d) }
			}
		}
		nd.mod_m = nm
	}
}

// Fit Kronecker 4x4 (x) 4x4 tensor product: L_4(a>>2, b>>2) * R_4(a&3, b&3) strictly on fit_split!
ms_fit_tensor_kron :: proc "contextless" (
	p_hi, p_lo: Ms_Prim,
	res: ^[MS_N][MS_N]i16,
	omg: ^cap.Cap_Omega,
	fit_split: int,
	fit_calls: ^u64,
	cell_ops: ^u64,
) -> (org_out: Ms_Field_Organ, ok: bool) {
	if p_hi == .RANK1 || p_lo == .RANK1 || p_hi == .ULTRA_2ADIC || p_lo == .ULTRA_2ADIC {
		return {}, false
	}
	if fit_calls != nil { fit_calls^ += 1 }
	best_l2: i64 = 0
	// All 8 canonical binary sign patterns (1, s1, s2, s3) for 4-bin L_4 (zero arbitrary bias!).
	for si in 0..<8 {
		l_lut: [16]i8
		r_lut: [16]i8
		l_lut[0] = 1
		l_lut[1] = 1 if (si & 1) == 0 else -1
		l_lut[2] = 1 if (si & 2) == 0 else -1
		l_lut[3] = 1 if (si & 4) == 0 else -1

		for _ in 0..<6 {
			// Fit R_4 holding L_4 fixed!
			rc: [4]i64; rp2: [4]i64
			for a in 0..<MS_N {
				for b in 0..<MS_N {
					if cell_ops != nil { cell_ops^ += 1 }
					if !cap.cap_omega_has(omg, a, b) { continue }
					if fit_split >= 0 && ms_split_half(a, b) != fit_split { continue }
					ev := i64(res[a][b])
					if ev > 12 || ev < -12 { continue }
					lh := i64(l_lut[ms_node_lut_idx(p_hi, a >> 2, b >> 2) & 3])
					if lh == 0 { continue }
					rk := ms_node_lut_idx(p_lo, a & 3, b & 3) & 3
					rc[rk] += ev * lh
					rp2[rk] += lh * lh
				}
			}
			for k in 0..<4 {
				r_lut[k] = i8(crd.crd_clamp(i32(ms_div_round_i64(rc[k], rp2[k])), -4, 4)) if rp2[k] > 0 else 0
			}
			// Fit L_4 holding R_4 fixed!
			lc: [4]i64; lp2: [4]i64
			for a in 0..<MS_N {
				for b in 0..<MS_N {
					if cell_ops != nil { cell_ops^ += 1 }
					if !cap.cap_omega_has(omg, a, b) { continue }
					if fit_split >= 0 && ms_split_half(a, b) != fit_split { continue }
					ev := i64(res[a][b])
					if ev > 12 || ev < -12 { continue }
					rh := i64(r_lut[ms_node_lut_idx(p_lo, a & 3, b & 3) & 3])
					if rh == 0 { continue }
					lk := ms_node_lut_idx(p_hi, a >> 2, b >> 2) & 3
					lc[lk] += ev * rh
					lp2[lk] += rh * rh
				}
			}
			for k in 0..<4 {
				l_lut[k] = i8(crd.crd_clamp(i32(ms_div_round_i64(lc[k], lp2[k])), -4, 4)) if lp2[k] > 0 else 0
			}
		}

		cand: Ms_Field_Organ
		cand.top_op = .TENSOR_KRON
		cand.gen = 1
		cand.n_nodes = 3
		cand.pack_b = 10 // 4 B L_4 + 4 B R_4 + 2 B header
		cand.nodes[0] = Ms_Field_Node{op = .PRIMITIVE, prim = p_hi, lhs = 0xFF, rhs = 0xFF, lut = l_lut}
		cand.nodes[1] = Ms_Field_Node{op = .PRIMITIVE, prim = p_lo, lhs = 0xFF, rhs = 0xFF, lut = r_lut}
		cand.nodes[2] = Ms_Field_Node{op = .TENSOR_KRON, lhs = 0, rhs = 1}
		d := ms_eval_l2_drop(res, omg, &cand, fit_split, cell_ops)
		if d > best_l2 {
			best_l2 = d
			org_out = cand
			ok = true
		}
	}
	return
}

// Fit antisymmetric pointwise commutator: X(a^b) * A((a-b)&15) where A((-d)&15) = -A(d)!
ms_fit_add_comm :: proc "contextless" (
	p1, p2: Ms_Prim,
	res: ^[MS_N][MS_N]i16,
	omg: ^cap.Cap_Omega,
	fit_split: int,
	fit_calls: ^u64,
	cell_ops: ^u64,
) -> (org_out: Ms_Field_Organ, ok: bool) {
	// Identical or symmetric-only pairs collapse identically to 0 (sterile algebraic collapse!).
	if p1 == p2 || (p1 == .XOR_DYADIC && p2 == .ULTRA_2ADIC) || (p1 == .ULTRA_2ADIC && p2 == .XOR_DYADIC) {
		return {}, false
	}
	if !((p1 == .XOR_DYADIC && p2 == .CIRCULANT) || (p1 == .CIRCULANT && p2 == .XOR_DYADIC)) {
		return {}, false
	}
	if fit_calls != nil { fit_calls^ += 1 }

	// First check genuine antisymmetry signal on paired observed (a,b),(b,a) entries in fit_split!
	anti_score: i64 = 0
	sym_score: i64 = 0
	pairs: i64 = 0
	for a in 0..<MS_N {
		for b in (a + 1)..<MS_N {
			if cell_ops != nil { cell_ops^ += 1 }
			if !cap.cap_omega_has(omg, a, b) || !cap.cap_omega_has(omg, b, a) { continue }
			if fit_split >= 0 && (ms_split_half(a, b) != fit_split || ms_split_half(b, a) != fit_split) { continue }
			e1 := i64(res[a][b]); e2 := i64(res[b][a])
			if ms_abs_i64(e1) > 12 || ms_abs_i64(e2) > 12 { continue }
			anti_score += ms_abs_i64(e1 + e2)
			sym_score += ms_abs_i64(e1 - e2)
			pairs += 1
		}
	}
	if pairs < 6 || anti_score * 2 > sym_score {
		return {}, false
	}

	best_l2: i64 = 0
	inits := [3][16]i8{
		{0, 1, -1, 1, -1, 1, -1, 1, 0, -1, 1, -1, 1, -1, 1, -1},
		{0, 1, 1, 1, 1, 1, 1, 1, 0, -1, -1, -1, -1, -1, -1, -1},
		{0, 2, -1, 2, -1, 1, -2, 1, 0, -1, 2, -1, 1, -2, 1, -2},
	}
	for si in 0..<3 {
		x_lut: [16]i8
		a_lut: [16]i8
		a_lut = inits[si]
		for _ in 0..<6 {
			xc: [16]i64; xp2: [16]i64
			for a in 0..<MS_N {
				for b in 0..<MS_N {
					if cell_ops != nil { cell_ops^ += 1 }
					if !cap.cap_omega_has(omg, a, b) { continue }
					if fit_split >= 0 && ms_split_half(a, b) != fit_split { continue }
					ev := i64(res[a][b])
					if ev > 12 || ev < -12 { continue }
					av := i64(a_lut[(a - b) & 15])
					if av == 0 { continue }
					xi := (a ~ b) & 15
					xc[xi] += ev * av; xp2[xi] += av * av
				}
			}
			for k in 0..<16 {
				x_lut[k] = i8(crd.crd_clamp(i32(ms_div_round_i64(xc[k], xp2[k])), -4, 4)) if xp2[k] > 0 else 0
			}
			ac: [16]i64; ap2: [16]i64
			for a in 0..<MS_N {
				for b in 0..<MS_N {
					if cell_ops != nil { cell_ops^ += 1 }
					if !cap.cap_omega_has(omg, a, b) { continue }
					if fit_split >= 0 && ms_split_half(a, b) != fit_split { continue }
					ev := i64(res[a][b])
					if ev > 12 || ev < -12 { continue }
					xv := i64(x_lut[(a ~ b) & 15])
					if xv == 0 { continue }
					di := (a - b) & 15
					ac[di] += ev * xv; ap2[di] += xv * xv
				}
			}
			// Enforce exact odd symmetry A((-d)&15) = -A(d), A(0)=A(8)=0!
			a_lut[0] = 0; a_lut[8] = 0
			for d in 1..<8 {
				od := (16 - d) & 15
				num := ac[d] - ac[od]
				den := ap2[d] + ap2[od]
				v := i8(crd.crd_clamp(i32(ms_div_round_i64(num, den)), -4, 4)) if den > 0 else 0
				a_lut[d] = v
				a_lut[od] = -v
			}
		}
		cand: Ms_Field_Organ
		cand.top_op = .ADD_COMM
		cand.gen = 1
		cand.n_nodes = 3
		cand.pack_b = 25 // 16 B XOR + 7 B odd CIRC + 2 B header
		cand.nodes[0] = Ms_Field_Node{op = .PRIMITIVE, prim = .XOR_DYADIC, lhs = 0xFF, rhs = 0xFF, lut = x_lut}
		cand.nodes[1] = Ms_Field_Node{op = .PRIMITIVE, prim = .CIRCULANT, lhs = 0xFF, rhs = 0xFF, lut = a_lut}
		cand.nodes[2] = Ms_Field_Node{op = .ADD_COMM, lhs = 0, rhs = 1}
		d := ms_eval_l2_drop(res, omg, &cand, fit_split, cell_ops)
		if d > best_l2 {
			best_l2 = d
			org_out = cand
			ok = true
		}
	}
	return
}

// Fit exact basis matrix commutator s * [X_k, C_d] on fit_split (256 basis pairs!).
ms_fit_mat_comm :: proc "contextless" (
	p1, p2: Ms_Prim,
	res: ^[MS_N][MS_N]i16,
	omg: ^cap.Cap_Omega,
	fit_split: int,
	fit_calls: ^u64,
	cell_ops: ^u64,
) -> (org_out: Ms_Field_Organ, ok: bool) {
	// Exact algebraic commutativity: [X, X] == 0 and [C, C] == 0 (sterile!).
	if !((p1 == .XOR_DYADIC && p2 == .CIRCULANT) || (p1 == .CIRCULANT && p2 == .XOR_DYADIC)) {
		return {}, false
	}
	if fit_calls != nil { fit_calls^ += 1 }
	best_l2: i64 = 0
	for k in 0..<MS_N {
		for d in 0..<MS_N {
			corr: i64 = 0
			p2s: i64 = 0
			for a in 0..<MS_N {
				b1 := ((a ~ k) - d) & 15
				b2 := ((a - d) & 15) ~ k
				if b1 == b2 { continue }
				if cell_ops != nil { cell_ops^ += 1 }
				if cap.cap_omega_has(omg, a, b1) && (fit_split < 0 || ms_split_half(a, b1) == fit_split) {
					ev := i64(res[a][b1])
					if ev >= -12 && ev <= 12 { corr += ev; p2s += 1 }
				}
				if cap.cap_omega_has(omg, a, b2) && (fit_split < 0 || ms_split_half(a, b2) == fit_split) {
					ev := i64(res[a][b2])
					if ev >= -12 && ev <= 12 { corr -= ev; p2s += 1 }
				}
			}
			if p2s < 6 { continue }
			sc := i8(crd.crd_clamp(i32(ms_div_round_i64(corr, p2s)), -8, 8))
			if sc == 0 { continue }
			drop := 2 * i64(sc) * corr - i64(sc) * i64(sc) * p2s
			if drop > best_l2 {
				best_l2 = drop
				org_out = {}
				org_out.top_op = .MAT_COMM
				org_out.gen = 1
				org_out.n_nodes = 1
				org_out.pack_b = 4 // k(1) + d(1) + scale(1) + hdr(1)
				org_out.nodes[0] = Ms_Field_Node{op = .MAT_COMM, k_idx = u8(k), d_idx = u8(d), scale = sc, lhs = 0xFF, rhs = 0xFF}
				ok = true
			}
		}
	}
	return
}

// Flatten a gene DAG (up to depth 4) into `(base_prim, chain_ops[], chain_prims[], n_chain)`!
// Handles chains built from GATE_SGN, PROMOTE, and HADAMARD over ANY Gen-0..Gen-3 carrier!
ms_flatten_mod_chain :: proc "contextless" (
	rep: ^Ms_Field_Rep,
	gene_idx: u8,
) -> (base_prim: Ms_Prim, ops: [4]Ms_Field_Op, mprims: [4]Ms_Prim, n_mods: int, ok: bool) {
	rev_ops: [4]Ms_Field_Op
	rev_prims: [4]Ms_Prim
	cur := gene_idx
	for n_mods < 4 {
		if cur >= rep.count || !rep.genes[cur].active { return {}, {}, {}, 0, false }
		g := rep.genes[cur]
		if g.op == .PRIMITIVE {
			base_prim = Ms_Prim(g.prim)
			for i in 0..<n_mods {
				ops[i] = rev_ops[n_mods - 1 - i]
				mprims[i] = rev_prims[n_mods - 1 - i]
			}
			return base_prim, ops, mprims, n_mods, true
		}
		if g.op == .GATE_SGN || g.op == .PROMOTE || g.op == .HADAMARD {
			if g.p2 >= rep.count || rep.genes[g.p2].op != .PRIMITIVE { return {}, {}, {}, 0, false }
			rev_ops[n_mods] = g.op
			rev_prims[n_mods] = Ms_Prim(rep.genes[g.p2].prim)
			n_mods += 1
			cur = g.p1
			continue
		}
		return {}, {}, {}, 0, false
	}
	return {}, {}, {}, 0, false
}

ms_fill_mod_wmask :: proc "contextless" (
	wmask: ^[MS_N][MS_N]i8,
	n_mods: int,
	mods: ^[4]Ms_Field_Node,
	cell_ops: ^u64,
) {
	for a in 0..<MS_N {
		for b in 0..<MS_N {
			if cell_ops != nil { cell_ops^ += 1 }
			w: i32 = 1
			for mi in 0..<n_mods {
				nd := &mods[mi]
				switch nd.op {
				case .GATE_SGN:
					w *= 1 if ms_node_mod_bit(nd, a, b) != 0 else -1
				case .PROMOTE:
					w *= 1 if ms_node_mod_bit(nd, a, b) != 0 else 0
				case .HADAMARD:
					if nd.prim == .RANK1 {
						w *= cap.cap_factor_eval(&nd.fac, a, b)
					} else {
						w *= i32(nd.lut[ms_node_lut_idx(nd.prim, a, b)])
					}
				case .PRIMITIVE, .ADD, .SUB, .TENSOR_KRON, .ADD_COMM, .MAT_COMM:
				}
				if w == 0 { break }
			}
			wmask[a][b] = i8(crd.crd_clamp(w, -12, 12))
		}
	}
}

ms_eval_chain_except :: proc "contextless" (
	base_nd: ^Ms_Field_Node,
	n_mods: int,
	mods: ^[4]Ms_Field_Node,
	skip_mi: int,
	out: ^[MS_N][MS_N]i32,
) {
	tmp: Ms_Field_Organ
	tmp.active = true
	tmp.nodes[0] = base_nd^
	cnt := 1
	for mj in 0..<n_mods {
		if mj == skip_mi { continue }
		tmp.nodes[cnt] = mods[mj]
		tmp.nodes[cnt].lhs = u8(cnt - 1)
		cnt += 1
	}
	tmp.n_nodes = u8(cnt)
	for a in 0..<MS_N {
		for b in 0..<MS_N {
			out[a][b] = ms_organ_eval(&tmp, a, b)
		}
	}
}

// Fit ANY single .FIELD gene in `rep` strictly on `fit_split` (0 = Omega_A)!
ms_fit_gene :: proc "contextless" (
	org: ^Ms_Organism,
	rep: ^Ms_Field_Rep,
	gene_idx: u8,
	fit_split: int,
	rng: ^u64, // nil for deterministic multi-start
) -> (best: Ms_Field_Organ, ok: bool) {
	if gene_idx >= rep.count || !rep.genes[gene_idx].active || org.e.count == 0 { return }
	g := rep.genes[gene_idx]
	res: [MS_N][MS_N]i16
	ms_unpack_e(org, &res)

	if g.op == .PRIMITIVE {
		org.cand_evals += 1
		wm: [MS_N][MS_N]i8
		for a in 0..<MS_N { for b in 0..<MS_N { wm[a][b] = 1 } }
		nd: Ms_Field_Node
		fok, snz := ms_fit_prim_weighted(Ms_Prim(g.prim), &res, &org.omega, &wm, fit_split, &nd, &org.fit_calls, &org.prim_cell_ops)
		if !fok { return }
		best = Ms_Field_Organ{gene_idx = gene_idx, gen = 0, top_op = .PRIMITIVE, n_nodes = 1, pack_b = g.pack_b, spec_nz = snz}
		best.nodes[0] = nd
		return best, true
	}

	if g.op == .TENSOR_KRON {
		org.cand_evals += 1
		p1 := Ms_Prim(rep.genes[g.p1].prim)
		p2 := Ms_Prim(rep.genes[g.p2].prim)
		cand, tok := ms_fit_tensor_kron(p1, p2, &res, &org.omega, fit_split, &org.fit_calls, &org.prim_cell_ops)
		if !tok { return }
		cand.gene_idx = gene_idx; cand.gen = g.gen; cand.pack_b = g.pack_b
		return cand, true
	}

	if g.op == .ADD_COMM {
		org.cand_evals += 1
		p1 := Ms_Prim(rep.genes[g.p1].prim)
		p2 := Ms_Prim(rep.genes[g.p2].prim)
		cand, aok := ms_fit_add_comm(p1, p2, &res, &org.omega, fit_split, &org.fit_calls, &org.prim_cell_ops)
		if !aok { return }
		cand.gene_idx = gene_idx; cand.gen = g.gen; cand.pack_b = g.pack_b
		return cand, true
	}

	if g.op == .MAT_COMM {
		org.cand_evals += 1
		p1 := Ms_Prim(rep.genes[g.p1].prim)
		p2 := Ms_Prim(rep.genes[g.p2].prim)
		cand, mok := ms_fit_mat_comm(p1, p2, &res, &org.omega, fit_split, &org.fit_calls, &org.prim_cell_ops)
		if !mok { return }
		cand.gene_idx = gene_idx; cand.gen = g.gen; cand.pack_b = g.pack_b
		return cand, true
	}

	if g.op == .ADD || g.op == .SUB {
		// Fit p1, then fit p2 on residual (res - p1). Tracked separately to test redundancy vs 2 Gen-0 organs!
		org.cand_evals += 1
		if rep.genes[g.p1].op != .PRIMITIVE || rep.genes[g.p2].op != .PRIMITIVE { return }
		wm: [MS_N][MS_N]i8
		for a in 0..<MS_N { for b in 0..<MS_N { wm[a][b] = 1 } }
		n0: Ms_Field_Node; n1: Ms_Field_Node
		ok0, s0 := ms_fit_prim_weighted(Ms_Prim(rep.genes[g.p1].prim), &res, &org.omega, &wm, fit_split, &n0, &org.fit_calls, &org.prim_cell_ops)
		if !ok0 { return }
		tmp0: Ms_Field_Organ; tmp0.active = true; tmp0.n_nodes = 1; tmp0.nodes[0] = n0
		res2 := res
		for a in 0..<MS_N {
			for b in 0..<MS_N {
				org.prim_cell_ops += 1
				if cap.cap_omega_has(&org.omega, a, b) {
					res2[a][b] = i16(crd.crd_clamp(i32(res[a][b]) - ms_organ_eval(&tmp0, a, b), -32, 32))
				}
			}
		}
		ok1, s1 := ms_fit_prim_weighted(Ms_Prim(rep.genes[g.p2].prim), &res2, &org.omega, &wm, fit_split, &n1, &org.fit_calls, &org.prim_cell_ops)
		if !ok1 { return }
		if g.op == .SUB {
			// Flip sign of n1 so eval(ADD) or SUB works cleanly
			if n1.prim == .RANK1 { n1.fac.u_bits = ~n1.fac.u_bits }
			else { for i in 0..<16 { n1.lut[i] = -n1.lut[i] } }
		}
		best = Ms_Field_Organ{gene_idx = gene_idx, gen = g.gen, top_op = g.op, n_nodes = 3, pack_b = g.pack_b, spec_nz = s0 + s1}
		best.nodes[0] = n0
		best.nodes[1] = n1
		best.nodes[2] = Ms_Field_Node{op = g.op, lhs = 0, rhs = 1}
		return best, true
	}

	// Recursive chain: GATE_SGN / PROMOTE / HADAMARD up to depth 4!
	base_prim, ops, mprims, n_mods, fok := ms_flatten_mod_chain(rep, gene_idx)
	if !fok || n_mods == 0 { return }

	best_l2: i64 = 0
	wm: [MS_N][MS_N]i8
	base_eval: [MS_N][MS_N]i32

	// Fast exact enumeration for single ULTRA_2ADIC binary gate/promoter!
	if n_mods == 1 && mprims[0] == .ULTRA_2ADIC && (ops[0] == .GATE_SGN || ops[0] == .PROMOTE) {
		limit: u16 = 16 if ops[0] == .GATE_SGN else 31
		for mval in u16(1)..<limit {
			org.cand_evals += 1
			mods: [4]Ms_Field_Node
			mods[0] = Ms_Field_Node{op = ops[0], prim = .ULTRA_2ADIC, mod_m = mval}
			ms_fill_mod_wmask(&wm, 1, &mods, &org.prim_cell_ops)
			bnd: Ms_Field_Node
			bok, snz := ms_fit_prim_weighted(base_prim, &res, &org.omega, &wm, fit_split, &bnd, &org.fit_calls, &org.prim_cell_ops)
			if !bok { continue }
			cand: Ms_Field_Organ
			cand.n_nodes = 2; cand.nodes[0] = bnd; cand.nodes[1] = mods[0]; cand.nodes[1].lhs = 0; cand.spec_nz = snz
			d := ms_eval_l2_drop(&res, &org.omega, &cand, fit_split, &org.prim_cell_ops)
			if d > best_l2 {
				best_l2 = d; best = cand; ok = true
			}
		}
	} else {
		n_starts := 8 if (n_mods >= 2 || ops[0] == .HADAMARD) else 6
		seeds := [8]u16{0xFFFF, 0xAAAA, 0xCCCC, 0xF0F0, 0x00FF, 0x55AA, 0x33CC, 0x0F0F}
		for sidx in 0..<n_starts {
			org.cand_evals += 1
			mods: [4]Ms_Field_Node
			for mi in 0..<n_mods {
				mods[mi] = Ms_Field_Node{op = ops[mi], prim = mprims[mi]}
				sm := (rng^ if rng != nil else u64(0x9E37_79B9) * u64(sidx + 1)) + u64(mi + 1) * 0xBF58_476D
				if sidx == 0 && rng == nil {
					mods[mi].mod_m = 0xFFFF
					mods[mi].mod_u = 0xAAAA
					mods[mi].mod_v = 0xCCCC
					for k in 0..<16 { mods[mi].lut[k] = 1 }
				} else if sidx < 4 && mi == 0 && rng == nil {
					mods[mi].mod_m = seeds[sidx]
					mods[mi].mod_u = u16(ms_sm64(&sm) & 0xFFFF)
					mods[mi].mod_v = u16(ms_sm64(&sm) & 0xFFFF)
					for k in 0..<16 { mods[mi].lut[k] = 1 if (ms_sm64(&sm) & 1) == 0 else -1 }
				} else {
					mods[mi].mod_m = u16(ms_sm64(&sm) & 0xFFFF)
					mods[mi].mod_u = u16(ms_sm64(&sm) & 0xFFFF)
					mods[mi].mod_v = u16(ms_sm64(&sm) & 0xFFFF)
					for k in 0..<16 { mods[mi].lut[k] = 1 if (ms_sm64(&sm) & 1) == 0 else -1 }
				}
				if mprims[mi] == .ULTRA_2ADIC {
					mods[mi].mod_m &= 0x1F
					if mods[mi].mod_m == 0 { mods[mi].mod_m = 0x1E }
				}
				mods[mi].fac = cap.Cap_Factor{u_bits = mods[mi].mod_u, v_bits = mods[mi].mod_v, u_mask = 0xFFFF, v_mask = 0xFFFF, scale = 1}
			}

			bnd: Ms_Field_Node
			snz: u8 = 0
			valid := false
			for _ in 0..<6 {
				ms_fill_mod_wmask(&wm, n_mods, &mods, &org.prim_cell_ops)
				bok: bool
				bok, snz = ms_fit_prim_weighted(base_prim, &res, &org.omega, &wm, fit_split, &bnd, &org.fit_calls, &org.prim_cell_ops)
				if !bok { valid = false; break }
				valid = true
				for mi in 0..<n_mods {
					ms_eval_chain_except(&bnd, n_mods, &mods, mi, &base_eval)
					ms_update_mod_node(&mods[mi], &res, &org.omega, &base_eval, fit_split, &org.mod_em_calls, &org.prim_cell_ops)
				}
			}
			if !valid { continue }
			ms_fill_mod_wmask(&wm, n_mods, &mods, &org.prim_cell_ops)
			bok: bool
			bok, snz = ms_fit_prim_weighted(base_prim, &res, &org.omega, &wm, fit_split, &bnd, &org.fit_calls, &org.prim_cell_ops)
			if !bok { continue }
			cand: Ms_Field_Organ
			cand.nodes[0] = bnd
			for mi in 0..<n_mods {
				cand.nodes[mi + 1] = mods[mi]
				cand.nodes[mi + 1].lhs = u8(mi)
			}
			cand.n_nodes = u8(n_mods + 1)
			cand.spec_nz = snz
			d := ms_eval_l2_drop(&res, &org.omega, &cand, fit_split, &org.prim_cell_ops)
			if d > best_l2 {
				best_l2 = d; best = cand; ok = true
			}
		}
	}

	if ok {
		best.gene_idx = gene_idx
		best.gen = g.gen
		best.top_op = g.op
		best.pack_b = g.pack_b
	}
	return
}

// Exact honest packed byte cost for a candidate offspring gene (zero favoritism!).
ms_offspring_bytes :: proc "contextless" (rep: ^Ms_Field_Rep, op: Ms_Field_Op, p1, p2: u8) -> u8 {
	b1 := rep.genes[p1].pack_b
	pm := Ms_Prim(rep.genes[p2].prim)
	switch op {
	case .PRIMITIVE:   return ms_prim_bytes(pm)
	case .GATE_SGN:    return b1 + ms_mod_bytes(pm) + 2
	case .PROMOTE:     return b1 + ms_mod_bytes(pm) + 2
	case .HADAMARD:    return b1 + ms_prim_bytes(pm) + 2
	case .ADD, .SUB:   return b1 + rep.genes[p2].pack_b + 2 // full cost of both!
	case .TENSOR_KRON: return 10 // 4 B L_4 + 4 B R_4 + 2 B hdr
	case .ADD_COMM:    return 25 // 16 B XOR + 7 B odd CIRC + 2 B hdr
	case .MAT_COMM:    return 4  // k + d + scale + hdr
	}
	return 32
}

// Check if two parents with `op` are algebraically valid & non-trivial.
ms_pair_valid :: proc "contextless" (rep: ^Ms_Field_Rep, op: Ms_Field_Op, p1, p2: u8, max_gen: u8, allow_expanded: bool) -> (child_gen: u8, ok: bool) {
	if p1 >= rep.count || p2 >= rep.count { return 0, false }
	g1 := rep.genes[p1]; g2 := rep.genes[p2]
	if !g1.active || !g2.active { return 0, false }
	if !allow_expanded && op != .GATE_SGN && op != .PROMOTE { return 0, false }

	switch op {
	case .PRIMITIVE: return 0, false
	case .GATE_SGN, .PROMOTE, .HADAMARD:
		if g2.op != .PRIMITIVE { return 0, false }
		// Avoid self-mating with identical base/mod primitive!
		if g1.op == .PRIMITIVE && p1 == p2 { return 0, false }
		// Avoid duplicate modulator primitive already in direct chain (e.g. RANK1 gated by XOR twice)
		if g1.op != .PRIMITIVE && (g1.op == .GATE_SGN || g1.op == .PROMOTE || g1.op == .HADAMARD) {
			if g1.p2 == p2 && g1.op == op { return 0, false }
			_, _, mps, nm, fok := ms_flatten_mod_chain(rep, p1)
			if !fok || nm >= 3 { return 0, false }
			for mi in 0..<nm { if mps[mi] == Ms_Prim(g2.prim) { return 0, false } }
		}
		// Require chain-friendly parent g1!
		if g1.op != .PRIMITIVE && g1.op != .GATE_SGN && g1.op != .PROMOTE && g1.op != .HADAMARD { return 0, false }
		cg := g1.gen + 1
		return cg, cg <= max_gen
	case .ADD, .SUB:
		if g1.op != .PRIMITIVE || g2.op != .PRIMITIVE || p1 >= p2 { return 0, false }
		return 1, max_gen >= 1
	case .TENSOR_KRON:
		if g1.op != .PRIMITIVE || g2.op != .PRIMITIVE { return 0, false }
		if g1.prim == u8(Ms_Prim.RANK1) || g2.prim == u8(Ms_Prim.RANK1) { return 0, false }
		if g1.prim == u8(Ms_Prim.ULTRA_2ADIC) || g2.prim == u8(Ms_Prim.ULTRA_2ADIC) { return 0, false }
		return 1, max_gen >= 1
	case .ADD_COMM, .MAT_COMM:
		if g1.op != .PRIMITIVE || g2.op != .PRIMITIVE { return 0, false }
		if !((g1.prim == u8(Ms_Prim.XOR_DYADIC) && g2.prim == u8(Ms_Prim.CIRCULANT))) { return 0, false }
		return 1, max_gen >= 1
	}
	return 0, false
}

// One MEIOSIS evolutionary step on .FIELD with strict Omega_A fit / Omega_B Bit-MDL gate,
// functional-equivalence auditing, and atomic cross-state (org, rep) commit!
ms_evolve_step :: proc "contextless" (
	org: ^Ms_Organism,
	rep: ^Ms_Field_Rep,
	max_gen_allowed: u8,
	allow_repro: bool,
	promote_to_rep: bool,
	allow_expanded: bool,
	random_mode: bool,
	op_budget: u64, // 0 = unbounded
	rng: ^u64,
) -> (born: bool, new_species_born: bool) {
	// Stage 1: Try all existing species already in `rep`!
	best_gain: i64 = 0
	best_cand: Ms_Field_Organ
	best_is_new := false
	best_gene: Ms_Field_Gene
	found := false
	start_ops := org.prim_cell_ops

	for gi in u8(0)..<rep.count {
		if !rep.genes[gi].active || rep.genes[gi].gen > max_gen_allowed { continue }
		if !allow_expanded && rep.genes[gi].op != .PRIMITIVE && rep.genes[gi].op != .GATE_SGN && rep.genes[gi].op != .PROMOTE { continue }
		cand, ok := ms_fit_gene(org, rep, gi, 0, nil)
		if !ok { continue }
		gain, l1_drop := ms_score_mdl(org, &cand, 1)
		if gain > best_gain && l1_drop >= 24 {
			best_gain = gain; best_cand = cand; best_is_new = false; found = true
		}
	}

	// Stage 2: Check unexplained Omega_B residual!
	rem_l1: i64 = 0
	for a in 0..<MS_N {
		for b in 0..<MS_N {
			org.prim_cell_ops += 1
			if !cap.cap_omega_has(&org.omega, a, b) || ms_split_half(a, b) != 1 { continue }
			ev := i64(cap.cap_e_get(&org.e, a, b))
			if found {
				tmp := best_cand; tmp.active = true; tmp.sheltered = false
				ev -= i64(ms_organ_eval(&tmp, a, b))
			}
			rem_l1 += ms_abs_i64(ev)
		}
	}

	all_ops := [8]Ms_Field_Op{.GATE_SGN, .PROMOTE, .HADAMARD, .ADD, .SUB, .TENSOR_KRON, .ADD_COMM, .MAT_COMM}
	if allow_repro && max_gen_allowed >= 1 && (random_mode || rem_l1 >= 36) {
		base_count := rep.count
		if random_mode && rng != nil {
			// C3_RANDOM_REPRO: random valid (op, p1, p2) pairs under matched prim_cell_ops budget!
			for tries := 0; tries < 24; tries += 1 {
				if op_budget > 0 && (org.prim_cell_ops - start_ops) >= op_budget { break }
				if int(rep.count) >= MS_MAX_FGENES { break }
				op := all_ops[int(ms_sm64(rng) & 7)]
				p1 := u8(ms_sm64(rng) & 31)
				for p1 >= base_count { p1 -= base_count }
				p2 := u8(ms_sm64(rng) & 3)
				cg_gen, okv := ms_pair_valid(rep, op, p1, p2, max_gen_allowed, allow_expanded)
				if !okv { continue }
				cg := Ms_Field_Gene{subalg = .FIELD, op = op, gen = cg_gen, p1 = p1, p2 = p2, pack_b = ms_offspring_bytes(rep, op, p1, p2), active = true}
				tmp_idx := rep.count
				rep.genes[tmp_idx] = cg; rep.count += 1
				cand, fok := ms_fit_gene(org, rep, tmp_idx, 0, rng)
				rep.genes[tmp_idx] = {}; rep.count -= 1
				if !fok { continue }
				gain, l1_drop := ms_score_mdl(org, &cand, 1)
				min_bar := (best_gain + 40) if found else i64(56)
				if gain > min_bar && l1_drop >= 40 {
					best_gain = gain; best_cand = cand; best_is_new = true; best_gene = cg; found = true
				}
			}
		} else {
			// Residual-directed deterministic enumeration across all valid parent pairs!
			for p1 in u8(0)..<base_count {
				if op_budget > 0 && (org.prim_cell_ops - start_ops) >= op_budget { break }
				for p2 in u8(0)..<4 {
					for op in all_ops {
						if op_budget > 0 && (org.prim_cell_ops - start_ops) >= op_budget { break }
						cg_gen, okv := ms_pair_valid(rep, op, p1, p2, max_gen_allowed, allow_expanded)
						if !okv { continue }
						// Skip syntactic duplicates already in rep (tested in Stage 1!).
						dup := false
						for gi in u8(0)..<base_count {
							ex := rep.genes[gi]
							if ex.active && ex.op == op && ex.p1 == p1 && ex.p2 == p2 { dup = true; break }
						}
						if dup || int(rep.count) >= MS_MAX_FGENES { continue }

						cg := Ms_Field_Gene{subalg = .FIELD, op = op, gen = cg_gen, p1 = p1, p2 = p2, pack_b = ms_offspring_bytes(rep, op, p1, p2), active = true}
						tmp_idx := rep.count
						rep.genes[tmp_idx] = cg; rep.count += 1
						cand, fok := ms_fit_gene(org, rep, tmp_idx, 0, nil)
						rep.genes[tmp_idx] = {}; rep.count -= 1
						if !fok { continue }

						// Functional-equivalence & sterility audit!
						fh, mh, is_zero := ms_canon_hashes(&cand)
						if is_zero {
							org.sterile_rejects += 1
							continue
						}
						cg.func_hash = fh
						cg.mask_hash = mh
						// Flag mask/behavior equivalence vs existing species!
						equiv_hit := false
						for gi in u8(0)..<base_count {
							if rep.genes[gi].active && rep.genes[gi].func_hash != 0 && rep.genes[gi].func_hash == fh {
								cg.flags |= MS_SPEC_FUNC_EQUIV_DUP
								equiv_hit = true
							}
							if rep.genes[gi].active && rep.genes[gi].mask_hash != 0 && rep.genes[gi].mask_hash == mh {
								cg.flags |= MS_SPEC_MASK_EQUIV_DUP
							}
						}
						if equiv_hit { org.equiv_dups += 1; continue }

						gain, l1_drop := ms_score_mdl(org, &cand, 1)
						// Require ADD/SUB to strictly beat separate organs by +48 bits (otherwise redundant!).
						extra_bar: i64 = 48 if (op == .ADD || op == .SUB) else 32
						min_bar := (best_gain + extra_bar) if found else i64(56)
						min_l1: i64 = 24 if op == .MAT_COMM else 40
						if gain > min_bar && l1_drop >= min_l1 {
							cg.flags |= MS_SPEC_REP_NOVEL
							best_gain = gain; best_cand = cand; best_is_new = true; best_gene = cg; found = true
						}
					}
				}
			}
		}
	}

	if !found { return false, false }
	// Record canonical behavior hash for primitive/inherited hits too!
	if !best_is_new && best_cand.gene_idx < rep.count {
		fh, mh, _ := ms_canon_hashes(&best_cand)
		rep.genes[best_cand.gene_idx].func_hash = fh
		rep.genes[best_cand.gene_idx].mask_hash = mh
	}
	return ms_commit_gene_and_absorb(org, rep, &best_cand, best_gene, best_is_new, promote_to_rep)
}

// C7_FLAT_SYMBOLIC: flat symbolic search over depth-1 & depth-2 expressions directly from
// Gen-0 primitives with NO developmental repertoire inheritance, capped at `op_budget`!
ms_flat_symbolic_step :: proc "contextless" (
	org: ^Ms_Organism,
	max_gen_allowed: u8,
	op_budget: u64,
) -> bool {
	flat_rep: Ms_Field_Rep
	ms_rep_init_gen0(&flat_rep)
	// First evaluate Gen-0 primitives; then enumerate depth-1 & depth-2 flat expressions without keeping any evolved rep!
	best_gain: i64 = 0
	best_cand: Ms_Field_Organ
	found := false
	start_ops := org.prim_cell_ops

	for gi in u8(0)..<4 {
		cand, ok := ms_fit_gene(org, &flat_rep, gi, 0, nil)
		if !ok { continue }
		gain, l1_drop := ms_score_mdl(org, &cand, 1)
		if gain > best_gain && l1_drop >= 24 {
			best_gain = gain; best_cand = cand; found = true
		}
	}
	all_ops := [8]Ms_Field_Op{.GATE_SGN, .PROMOTE, .HADAMARD, .ADD, .SUB, .TENSOR_KRON, .ADD_COMM, .MAT_COMM}
	if max_gen_allowed >= 1 {
		for p1 in u8(0)..<4 {
			for p2 in u8(0)..<4 {
				for op in all_ops {
					if op_budget > 0 && (org.prim_cell_ops - start_ops) >= op_budget { break }
					cg_gen, okv := ms_pair_valid(&flat_rep, op, p1, p2, 1, true)
					if !okv { continue }
					cg := Ms_Field_Gene{subalg = .FIELD, op = op, gen = cg_gen, p1 = p1, p2 = p2, pack_b = ms_offspring_bytes(&flat_rep, op, p1, p2), active = true}
					flat_rep.genes[4] = cg; flat_rep.count = 5
					cand, fok := ms_fit_gene(org, &flat_rep, 4, 0, nil)
					flat_rep.genes[4] = {}; flat_rep.count = 4
					if !fok { continue }
					gain, l1_drop := ms_score_mdl(org, &cand, 1)
						min_bar := (best_gain + 32) if found else i64(56)
						min_l1: i64 = 24 if op == .MAT_COMM else 40
						if gain > min_bar && l1_drop >= min_l1 {
						best_gain = gain; best_cand = cand; found = true
					}
				}
			}
		}
	}
	if !found { return false }
	return ms_absorb_organ(org, &best_cand)
}
