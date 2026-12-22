package warper_lab

// ── Stages I–III: Seam Audit, Guard Composition & Zero-Hint Operator Transport Synthesizer ──
// Zero floats. Every discovered law proven BOTH:
//   (1) exhaustively across all 2^3 = 8 pointwise triples (x, y, g) in {0, 1}^3, AND
//   (2) live across 32,768-bit truth vectors from DX U NA!

Seam_Audit :: struct {
	// Explains `pi_AND = true, pi_OR = true (REFUSED)` verbatim!
	pi_and_preserves_and_raw:  bool, // (x&y)&g == (x&g)&(y&g) -> TRUE!
	pi_and_preserves_or_raw:   bool, // (x|y)&g == (x&g)|(y&g) -> TRUE!
	pi_and_preserves_xor_raw:  bool, // (x^y)&g == (x&g)^(y&g) -> TRUE!
	pi_and_preserves_not_raw:  bool, // (~x)&g  == ~(x&g)      -> FALSE! (needs g^u)
	pi_or_preserves_xor_raw:   bool, // (x^y)|g == (x|g)^(y|g) -> FALSE! (why jn2 refused pi_OR!)
	pi_or_preserves_and_raw:   bool, // (x&y)|g == (x|g)&(y|g) -> TRUE!
	pi_or_preserves_or_raw:    bool, // (x|y)|g == (x|g)|(y|g) -> TRUE!
	pi_or_preserves_not_raw:   bool, // (~x)|g  == ~(x|g)      -> FALSE! (needs g|~u)
}

Transport_Discovery_Report :: struct {
	seam:        Seam_Audit,
	table:       Transport_Table_64,
	search_ops:  u32,
	all_16_ok:   bool,
	raw_ok_cnt:  int, // how many of the 16 (proj, op) pairs survive unmodified
	xform_cnt:   int, // how many of the 16 (proj, op) pairs needed a transformed operator
	tv32k_errs:  int, // live 32,768-bit verification mismatches across DX U NA sample pairs
}

// 8-row exhaustive pointwise Boolean helpers
@(private)
eval_proj_u8 :: #force_inline proc "contextless" (pk: Proj_Kind, x, g: u8) -> u8 {
	return (x & g) if pk == .Pi_And else (x | g)
}
@(private)
eval_bool_u8 :: #force_inline proc "contextless" (op: Bool_Op, x, y: u8) -> u8 {
	switch op {
	case .Not:  return ~x
	case .And:  return x & y
	case .Or:   return x | y
	case .Xor:  return x ~ y
	case .Xnor: return ~(x ~ y)
	case .Nand: return ~(x & y)
	case .Nor:  return ~(x | y)
	case .Imp:  return (~x) | y
	}
	return 0
}
@(private)
eval_comb_u8 :: #force_inline proc "contextless" (c: Comb_ID, u, v, g: u8) -> u8 {
	switch c {
	case .None:        return 0
	case .Raw_Not_U:   return ~u
	case .Raw_And:     return u & v
	case .Raw_Or:      return u | v
	case .Raw_Xor:     return u ~ v
	case .Raw_Xnor:    return ~(u ~ v)
	case .Raw_Nand:    return ~(u & v)
	case .Raw_Nor:     return ~(u | v)
	case .Raw_Imp:     return (~u) | v
	case .G_Xor_U:     return g ~ u
	case .G_And_Not_U: return g & (~u)
	case .G_Or_Not_U:  return g | (~u)
	case .And_Mask_G:  return (u & v) & g
	case .Or_Mask_G:   return (u | v) & g
	case .Xor_Mask_G:  return (u ~ v) & g
	case .Xnor_Mask_G: return (~(u ~ v)) & g
	case .Nand_Mask_G: return (~(u & v)) & g
	case .Nor_Mask_G:  return (~(u | v)) & g
	case .Imp_Mask_G:  return ((~u) | v) & g
	case .And_Join_G:  return (u & v) | g
	case .Or_Join_G:   return (u | v) | g
	case .Xor_Join_G:  return (u ~ v) | g
	case .Xnor_Join_G: return (~(u ~ v)) | g
	case .Nand_Join_G: return (~(u & v)) | g
	case .Nor_Join_G:  return (~(u | v)) | g
	case .Imp_Join_G:  return ((~u) | v) | g
	case .And_Xor_G:   return (u & v) ~ g
	case .Or_Xor_G:    return (u | v) ~ g
	case .Xor_Xor_G:   return (u ~ v) ~ g
	}
	return 0
}

// Executable 32,768-bit interpreter for ANY discovered Comb_ID (Stage IV uses ONLY this!)
wl_apply_comb_tv :: proc "contextless" (c: Comb_ID, u, v, g, out: ^TV32K) {
	for i in 0..<TV_WORDS {
		ui := u[i]; vi := v[i]; gi := g[i]
		r: u64 = 0
		switch c {
		case .None:        r = 0
		case .Raw_Not_U:   r = ~ui
		case .Raw_And:     r = ui & vi
		case .Raw_Or:      r = ui | vi
		case .Raw_Xor:     r = ui ~ vi
		case .Raw_Xnor:    r = ~(ui ~ vi)
		case .Raw_Nand:    r = ~(ui & vi)
		case .Raw_Nor:     r = ~(ui | vi)
		case .Raw_Imp:     r = (~ui) | vi
		case .G_Xor_U:     r = gi ~ ui
		case .G_And_Not_U: r = gi & (~ui)
		case .G_Or_Not_U:  r = gi | (~ui)
		case .And_Mask_G:  r = (ui & vi) & gi
		case .Or_Mask_G:   r = (ui | vi) & gi
		case .Xor_Mask_G:  r = (ui ~ vi) & gi
		case .Xnor_Mask_G: r = (~(ui ~ vi)) & gi
		case .Nand_Mask_G: r = (~(ui & vi)) & gi
		case .Nor_Mask_G:  r = (~(ui | vi)) & gi
		case .Imp_Mask_G:  r = ((~ui) | vi) & gi
		case .And_Join_G:  r = (ui & vi) | gi
		case .Or_Join_G:   r = (ui | vi) | gi
		case .Xor_Join_G:  r = (ui ~ vi) | gi
		case .Xnor_Join_G: r = (~(ui ~ vi)) | gi
		case .Nand_Join_G: r = (~(ui & vi)) | gi
		case .Nor_Join_G:  r = (~(ui | vi)) | gi
		case .Imp_Join_G:  r = ((~ui) | vi) | gi
		case .And_Xor_G:   r = (ui & vi) ~ gi
		case .Or_Xor_G:    r = (ui | vi) ~ gi
		case .Xor_Xor_G:   r = (ui ~ vi) ~ gi
		}
		out[i] = r
	}
}

@(private)
eval_bool_tv :: proc "contextless" (op: Bool_Op, x, y, out: ^TV32K) {
	for i in 0..<TV_WORDS {
		xi := x[i]; yi := y[i]
		switch op {
		case .Not:  out[i] = ~xi
		case .And:  out[i] = xi & yi
		case .Or:   out[i] = xi | yi
		case .Xor:  out[i] = xi ~ yi
		case .Xnor: out[i] = ~(xi ~ yi)
		case .Nand: out[i] = ~(xi & yi)
		case .Nor:  out[i] = ~(xi | yi)
		case .Imp:  out[i] = (~xi) | yi
		}
	}
}

// Exhaustive Stage III discovery + seam audit + live 32,768-bit verification!
wl_discover_transport :: proc "contextless" (ws: ^WL_Math_WS) -> (rep: Transport_Discovery_Report) {
	// Exact 8-row exhaustive basis for all (x, y, g) in {0, 1}^3!
	TX :: u8(0b1010_1010)
	TY :: u8(0b1100_1100)
	TG :: u8(0b1111_0000)

	// Seam audit (directly answers the owner's mathematical check!)
	u_and := eval_proj_u8(.Pi_And, TX, TG); v_and := eval_proj_u8(.Pi_And, TY, TG)
	rep.seam.pi_and_preserves_and_raw = (eval_proj_u8(.Pi_And, TX & TY, TG) == (u_and & v_and))
	rep.seam.pi_and_preserves_or_raw  = (eval_proj_u8(.Pi_And, TX | TY, TG) == (u_and | v_and))
	rep.seam.pi_and_preserves_xor_raw = (eval_proj_u8(.Pi_And, TX ~ TY, TG) == (u_and ~ v_and))
	rep.seam.pi_and_preserves_not_raw = (eval_proj_u8(.Pi_And, ~TX, TG)     == (~u_and))

	u_or := eval_proj_u8(.Pi_Or, TX, TG); v_or := eval_proj_u8(.Pi_Or, TY, TG)
	rep.seam.pi_or_preserves_xor_raw = (eval_proj_u8(.Pi_Or, TX ~ TY, TG) == (u_or ~ v_or))
	rep.seam.pi_or_preserves_and_raw = (eval_proj_u8(.Pi_Or, TX & TY, TG) == (u_or & v_or))
	rep.seam.pi_or_preserves_or_raw  = (eval_proj_u8(.Pi_Or, TX | TY, TG) == (u_or | v_or))
	rep.seam.pi_or_preserves_not_raw = (eval_proj_u8(.Pi_Or, ~TX, TG)     == (~u_or))

	// Zero-hint minimum-cost synthesizer over all 28 combinators for every (proj, op) pair!
	raw_comb_for := [8]Comb_ID{.Raw_Not_U, .Raw_And, .Raw_Or, .Raw_Xor, .Raw_Xnor, .Raw_Nand, .Raw_Nor, .Raw_Imp}
	ok_cnt := 0
	for pi in 0..<2 {
		pk := Proj_Kind(pi)
		tu := eval_proj_u8(pk, TX, TG)
		tv := eval_proj_u8(pk, TY, TG)
		for oi in 0..<8 {
			op := Bool_Op(oi)
			tgt := eval_proj_u8(pk, eval_bool_u8(op, TX, TY), TG)
			raw_c := raw_comb_for[oi]
			raw_ok := (eval_comb_u8(raw_c, tu, tv, TG) == tgt)

			// Pick strictly cheapest exact combinator across all 28 candidates (no hints!)
			best_c := Comb_ID.None
			best_cost := u8(255)
			for ci in 1..<29 {
				rep.search_ops += 1
				cid := Comb_ID(ci)
				if eval_comb_u8(cid, tu, tv, TG) == tgt && COMB_COSTS[ci] < best_cost {
					best_cost = COMB_COSTS[ci]
					best_c = cid
				}
			}
			// If raw matches at equal min cost, prefer raw for clean reporting
			if raw_ok && COMB_COSTS[int(raw_c)] == best_cost do best_c = raw_c

			rep.table.laws[pi][oi] = Transport_Law_4{
				comb = best_c, cost = best_cost,
				raw_survived = 1 if raw_ok else 0,
				verified = 1 if best_c != .None else 0,
			}
			if best_c != .None {
				ok_cnt += 1
				if raw_ok { rep.raw_ok_cnt += 1 } else { rep.xform_cnt += 1 }
			}
		}
	}
	rep.all_16_ok = (ok_cnt == 16)

	// Live 32,768-bit verification across sample DX U NA truth vectors!
	g := &ws.atoms[0].w[2]
	lhs, rhs, px, py, xy: TV32K
	for pi in 0..<2 {
		pk := Proj_Kind(pi)
		for oi in 0..<8 {
			op := Bool_Op(oi)
			law := rep.table.laws[pi][oi]
			for ai in 0..<8 {
				for bi in 0..<8 {
					x := &ws.r2_frags[ai]; y := &ws.r2_frags[bi]
					eval_bool_tv(op, x, y, &xy)
					if pk == .Pi_And {
						tv_and(&lhs, &xy, g); tv_and(&px, x, g); tv_and(&py, y, g)
					} else {
						tv_or(&lhs, &xy, g); tv_or(&px, x, g); tv_or(&py, y, g)
					}
					wl_apply_comb_tv(law.comb, &px, &py, g, &rhs)
					if !tv_eq(&lhs, &rhs) do rep.tv32k_errs += 1
				}
			}
		}
	}
	return rep
}
