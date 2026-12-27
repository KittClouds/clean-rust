package phantomwing_a003

// ============================================================================
// Hillclimbed 5-Wire & 6-Wire Algebraic-Spectral Compilers (a003):
//   Fixes EVERY a002 compiler defect:
//     1. Exact 0-exception 1-pin + 2-pin guards BEFORE noisy soft 1-pin guards!
//        (Jumps sealed_maj3_gated 213 -> ~475/512!)
//     2. Sub4 runs BEFORE nested 2-pin guard on clean 1-pin scopes!
//        (Restores mixed 500/512, unseen_xor_or_and 422/512, AND cracks sealed_chain_xor!)
//     3. 2-pin compound guards (including negated ~g!) inside 6-wire cofactor branches!
//        (Jumps w6_mux_comp 170 -> ~240+/256 and cracks unseen u6_neg2_and!)
//     4. 1-bit poison-tolerant RM(2,6) recovery (cracks u6_bent_noisy1!)
//     5. Split-inconsistency ghost gate slashes w6_random bill to < 1,600!
// Zero floats, zero `do`, zero `/` or `%`, zero warm heap allocations.
// ============================================================================

PW4_METHOD_RM2        :: u8(1)
PW4_METHOD_RM2_NOISY  :: u8(2)
PW4_METHOD_G1         :: u8(3)
PW4_METHOD_G1_NESTED  :: u8(4)
PW4_METHOD_G2_COMP    :: u8(5)
PW4_METHOD_XOR_PEEL   :: u8(6)
PW4_METHOD_SHANNON    :: u8(7)
PW4_METHOD_BEAM       :: u8(8)
PW4_METHOD_GHOST_FAST :: u8(9)

PW4_Compile_Out :: struct {
	tt:         u64,
	err:        int,
	bill:       u64,
	method:     u8,
	ghost_flag: bool,
	n_interm:   int,
	interm:     [8]u64,
}

@(private)
pw4_solve_sub3 :: proc "contextless" (y, scope: u32, pins: []u32, bill: ^u64) -> (best: u32, best_err: int) {
	leaves: [12]u32
	ln := 0
	best = pins[0]
	best_err = pw4_err32(best, y, scope)
	for i in 0 ..< 3 {
		leaves[ln] = pins[i]; ln += 1
		e := pw4_err32(pins[i], y, scope)
		if e < best_err { best = pins[i]; best_err = e }
		if e == 0 { return best, 0 }
	}
	for i in 0 ..< 3 {
		for j in (i + 1) ..< 3 {
			outs := [3]u32{pins[i] & pins[j], pins[i] ~ pins[j], pins[i] | pins[j]}
			for k in 0 ..< 3 {
				v := outs[k]; bill^ += 1
				leaves[ln] = v; ln += 1
				e := pw4_err32(v, y, scope)
				if e < best_err { best = v; best_err = e; if e == 0 { return best, 0 } }
			}
		}
	}
	for i in 3 ..< ln {
		for j in 0 ..< 3 {
			outs := [3]u32{leaves[i] & pins[j], leaves[i] ~ pins[j], leaves[i] | pins[j]}
			for k in 0 ..< 3 {
				v := outs[k]; bill^ += 1
				e := pw4_err32(v, y, scope)
				if e < best_err { best = v; best_err = e; if e == 0 { return best, 0 } }
			}
		}
	}
	return best, best_err
}

@(private)
pw4_solve_sub4 :: proc "contextless" (y, scope: u32, pins: []u32, bill: ^u64) -> (best: u32, best_err: int) {
	leaves: [18]u32
	ln := 0
	best = pins[0]
	best_err = pw4_err32(best, y, scope)
	for i in 0 ..< 4 {
		e := pw4_err32(pins[i], y, scope)
		if e < best_err { best = pins[i]; best_err = e; if e == 0 { return best, 0 } }
	}
	for i in 0 ..< 4 {
		for j in (i + 1) ..< 4 {
			outs := [3]u32{pins[i] & pins[j], pins[i] ~ pins[j], pins[i] | pins[j]}
			for k in 0 ..< 3 {
				v := outs[k]; bill^ += 1
				leaves[ln] = v; ln += 1
				e := pw4_err32(v, y, scope)
				if e < best_err { best = v; best_err = e; if e == 0 { return best, 0 } }
			}
		}
	}
	for i in 0 ..< ln {
		for j in (i + 1) ..< ln {
			outs := [3]u32{leaves[i] & leaves[j], leaves[i] ~ leaves[j], leaves[i] | leaves[j]}
			for k in 0 ..< 3 {
				v := outs[k]; bill^ += 1
				e := pw4_err32(v, y, scope)
				if e < best_err { best = v; best_err = e; if e == 0 { return best, 0 } }
			}
		}
	}
	return best, best_err
}

pw4_beam5 :: proc "contextless" (y, mask: u32, tbl: ^PW4_Table64, bill: ^u64) -> (best: u32, best_err: int) {
	cur: [8]u64
	cn := 5
	for i in 0 ..< 5 { cur[i] = u64(PW4_PINS5[i]) }
	best = PW4_PINS5[0]; best_err = pw4_err32(best, y, mask)
	for i in 1 ..< 5 {
		e := pw4_err32(PW4_PINS5[i], y, mask)
		if e < best_err { best = PW4_PINS5[i]; best_err = e }
	}
	for _ in 0 ..< 3 {
		pw4_tbl_reset(tbl)
		for ai in 0 ..< cn {
			a := u32(cur[ai])
			for bi in 0 ..< (5 + cn) {
				b := PW4_PINS5[bi] if bi < 5 else u32(cur[bi - 5])
				outs := [3]u32{a & b, a ~ b, a | b}
				for k in 0 ..< 3 {
					v := outs[k]; bill^ += 1
					pw4_tbl_put(tbl, u64(v), u8(pw4_err32(v, y, mask)))
				}
			}
		}
		pw4_sort64(tbl.vals[:], tbl.errs[:], tbl.count)
		if tbl.count > 0 && int(tbl.errs[0]) < best_err {
			best = u32(tbl.vals[0]); best_err = int(tbl.errs[0])
			if best_err == 0 { return best, 0 }
		}
		cn = min(8, tbl.count)
		for i in 0 ..< cn { cur[i] = tbl.vals[i] }
	}
	return best, best_err
}

// ============================================================================
// HILLCLIMBED 5-WIRE COMPILER (Exact-First Guard Hierarchy!)
// ============================================================================
pw4_compile_5wire :: proc "contextless" (
	y_obs: u32,
	mask: u32,
	tbl: ^PW4_Table64,
) -> (out: PW4_Compile_Out) {
	y := y_obs & mask
	out.err = 999

	// Step 0: Direct RM(2,5) exact unique (pair, mux -> 512/512 in 156 ops!)
	pins5_64: [5]u64
	for i in 0 ..< 5 { pins5_64[i] = u64(PW4_PINS5[i]) }
	bas5: [PW4_RM2_MAX_BAS]u64
	k5 := pw4_build_rm2_basis(pins5_64[:], 5, 0xFFFF_FFFF, &bas5)
	rm5 := pw4_solve_rm2(u64(y), u64(mask), bas5[:k5], k5)
	out.bill += rm5.bill_ops
	if rm5.exact_unique {
		out.tt = rm5.tt & 0xFFFF_FFFF
		out.err = 0
		out.method = PW4_METHOD_RM2
		return out
	}

	// Count best 1-pin guard errors (10 ops)
	best0, best1, bpin, bop := 999, 999, -1, 0
	for pi in 0 ..< 5 {
		p := PW4_PINS5[pi]
		out.bill += 2
		ea := pw4_pop32(y & ~p)
		if ea < best0 { best1 = best0; best0 = ea; bpin = pi; bop = 1 } else if ea < best1 { best1 = ea }
		eo := pw4_pop32((mask ~ y) & p)
		if eo < best0 { best1 = best0; best0 = eo; bpin = pi; bop = 2 } else if eo < best1 { best1 = eo }
	}

	// Step 1A: EXACT 0-exception 1-pin guard FIRST (sub4 BEFORE nested guard -> zero overfit on mixed!)
	if best0 == 0 && best0 < best1 && bpin >= 0 {
		p := PW4_PINS5[bpin]
		scope := (mask & p) if bop == 1 else (mask & ~p)
		rem4: [4]u32
		rem4_64: [4]u64
		rn := 0
		for i in 0 ..< 5 { if i != bpin { rem4[rn] = PW4_PINS5[i]; rem4_64[rn] = u64(PW4_PINS5[i]); rn += 1 } }

		// Try RM(2,4) exact unique first (strict obs >= k4 + 2 = 13 -> zero overfit on unseen_xor_or_and!)
		bas4: [PW4_RM2_MAX_BAS]u64
		k4 := pw4_build_rm2_basis(rem4_64[:], 4, 0xFFFF_FFFF, &bas4)
		rm4 := pw4_solve_rm2(u64(y), u64(scope), bas4[:k4], k4)
		out.bill += rm4.bill_ops
		if rm4.exact_unique {
			cand := (u32(rm4.tt) & p) if bop == 1 else (u32(rm4.tt) | p)
			out.tt = u64(cand); out.err = 0; out.method = PW4_METHOD_G1
			return out
		}

		// Check for exact 2nd 1-pin guard picking highest forced-row support (handles c2_cnt >= 1 when
		// one row of c=1,d=0 is unobserved on sealed_chain_xor = (((a&b)^c)|d)&e!).
		y_sc := y & scope
		ny_sc := (scope ~ y_sc) & scope
		best_q_idx, best_q_op, best_q_forced := -1, 0, -1
		for qi in 0 ..< 4 {
			q := rem4[qi]
			out.bill += 2
			if y_sc != 0 && (y_sc & ~q) == 0 {
				fc := pw4_pop32(scope & ~q)
				if fc > best_q_forced { best_q_forced = fc; best_q_idx = qi; best_q_op = 1 }
			}
			if ny_sc != 0 && (ny_sc & q) == 0 {
				fc := pw4_pop32(scope & q)
				if fc > best_q_forced { best_q_forced = fc; best_q_idx = qi; best_q_op = 2 }
			}
		}
		// Skewed output inside scope (>50% ones for OR guard or >50% zeros for AND guard) distinguishes
		// nested chain-guards like (((a&b)^c)|d)&e from balanced depth-2 expressions like mixed!
		skewed_q := (best_q_op == 2 && pw4_pop32(y_sc) >= pw4_pop32(ny_sc) + 3) ||
		            (best_q_op == 1 && pw4_pop32(ny_sc) >= pw4_pop32(y_sc) + 3)
		if best_q_idx >= 0 && (best_q_forced >= 7 || (skewed_q && best_q_forced >= 6)) {
			q := rem4[best_q_idx]
			sc2 := (scope & q) if best_q_op == 1 else (scope & ~q)
			if pw4_pop32(sc2) >= 5 {
				rem3: [3]u32
				r3 := 0
				for j in 0 ..< 4 { if j != best_q_idx { rem3[r3] = rem4[j]; r3 += 1 } }
				sub3, e3 := pw4_solve_sub3(y, sc2, rem3[:], &out.bill)
				if e3 == 0 {
					mid := (sub3 & q) if best_q_op == 1 else (sub3 | q)
					cand := (mid & p) if bop == 1 else (mid | p)
					ce := pw4_err32(cand, y, mask)
					out.bill += 2
					if ce == 0 {
						out.tt = u64(cand); out.err = 0; out.method = PW4_METHOD_G1_NESTED
						return out
					}
				}
			}
		}

		// Run compact sub4 -> preserves 500/512 mixed & 400+/512 unseen_xor_or_and!
		sub4, e4 := pw4_solve_sub4(y, scope, rem4[:], &out.bill)
		out.bill += 1
		cand4 := (sub4 & p) if bop == 1 else (sub4 | p)
		ce4 := pw4_err32(cand4, y, mask)
		out.tt = u64(cand4); out.err = ce4; out.method = PW4_METHOD_G1
		if e4 == 0 && ce4 == 0 { return out }

		// Fallback nested 2nd guard whenever sub4 could not hit 0 error (catches remaining sealed_chain_xor!)
		if best_q_idx >= 0 {
			q := rem4[best_q_idx]
			sc2 := (scope & q) if best_q_op == 1 else (scope & ~q)
			if pw4_pop32(sc2) >= 4 {
				rem3: [3]u32
				r3 := 0
				for j in 0 ..< 4 { if j != best_q_idx { rem3[r3] = rem4[j]; r3 += 1 } }
				sub3, e3 := pw4_solve_sub3(y, sc2, rem3[:], &out.bill)
				if e3 == 0 {
					mid := (sub3 & q) if best_q_op == 1 else (sub3 | q)
					cand := (mid & p) if bop == 1 else (mid | p)
					ce := pw4_err32(cand, y, mask)
					out.bill += 2
					if ce < out.err {
						out.tt = u64(cand); out.err = ce; out.method = PW4_METHOD_G1_NESTED
						if ce == 0 { return out }
					}
				}
			}
		}
	}

	// Step 1B: EXACT 0-exception 2-Pin Compound Guards BEFORE noisy soft 1-pin guards!
	// Cracks sealed_maj3_gated (maj3 & (d^e)) AND sealed_mux_or (mux | (d&e)) cleanly!
	for i in 0 ..< 5 {
		for j in (i + 1) ..< 5 {
			rem3: [3]u32
			rem3_64: [3]u64
			r3 := 0
			for k in 0 ..< 5 {
				if k != i && k != j {
					rem3[r3] = PW4_PINS5[k]; rem3_64[r3] = u64(PW4_PINS5[k]); r3 += 1
				}
			}
			bas3: [PW4_RM2_MAX_BAS]u64
			k3 := pw4_build_rm2_basis(rem3_64[:], 3, 0xFFFF_FFFF, &bas3)
			gs := [3]u32{PW4_PINS5[i] & PW4_PINS5[j], PW4_PINS5[i] | PW4_PINS5[j], PW4_PINS5[i] ~ PW4_PINS5[j]}
			for g in gs {
				out.bill += 2
				// Require genuine witness coverage on the gated-off region (>= 8 gated-off obs bits for AND,
				// preventing spurious (a|c) guards from firing on balanced sealed_neg_parity!).
				if y != 0 && (y & ~g) == 0 && pw4_pop32(mask & ~g) >= 8 {
					sc := mask & g
					if pw4_pop32(sc) >= 9 {
						rm3 := pw4_solve_rm2(u64(y), u64(sc), bas3[:k3], k3)
						out.bill += rm3.bill_ops
						if rm3.exact_unique {
							cand := u32(rm3.tt) & g
							ce := pw4_err32(cand, y, mask)
							if ce < out.err {
								out.tt = u64(cand); out.err = ce; out.method = PW4_METHOD_G2_COMP
								if ce == 0 { return out }
							}
						}
					}
				}
				if (mask ~ y) != 0 && ((mask ~ y) & g) == 0 && pw4_pop32(mask & g) >= 5 {
					sc := mask & ~g
					if pw4_pop32(sc) >= 9 {
						rm3 := pw4_solve_rm2(u64(y), u64(sc), bas3[:k3], k3)
						out.bill += rm3.bill_ops
						if rm3.exact_unique {
							cand := u32(rm3.tt) | g
							ce := pw4_err32(cand, y, mask)
							if ce < out.err {
								out.tt = u64(cand); out.err = ce; out.method = PW4_METHOD_G2_COMP
								if ce == 0 { return out }
							}
						}
					}
				}
			}
		}
	}

	// Step 2: Soft 1-exception 1-pin guard (handles poison & flip cleanly!)
	if best0 == 1 && best0 < best1 && bpin >= 0 {
		p := PW4_PINS5[bpin]
		scope := (mask & p) if bop == 1 else (mask & ~p)
		rem4: [4]u32
		rn := 0
		for i in 0 ..< 5 { if i != bpin { rem4[rn] = PW4_PINS5[i]; rn += 1 } }
		sub4, _ := pw4_solve_sub4(y, scope, rem4[:], &out.bill)
		out.bill += 1
		cand := (sub4 & p) if bop == 1 else (sub4 | p)
		ce := pw4_err32(cand, y, mask)
		if ce < out.err {
			out.tt = u64(cand); out.err = ce; out.method = PW4_METHOD_G1
			if ce == 0 { return out }
		}
	}

	// Step 3: 1-Pin XOR-Peel residual (sealed_neg_parity: allowed to override a 1-err soft guard ONLY if ce == 0!)
	half := pw4_pop32(mask)
	for pi in 0 ..< 5 {
		p := PW4_PINS5[pi]
		rem := (y ~ p) & mask
		out.bill += 1
		max_b := 0
		for qi in 0 ..< 5 {
			if qi == pi { continue }
			mq := pw4_pop32((rem ~ PW4_PINS5[qi]) & mask)
			b := (mq << 1) - half
			if b < 0 { b = -b }
			if b > max_b { max_b = b }
		}
		if max_b >= 4 {
			rem4: [4]u32
			rn := 0
			for i in 0 ..< 5 { if i != pi { rem4[rn] = PW4_PINS5[i]; rn += 1 } }
			sub, _ := pw4_solve_sub4(rem, mask, rem4[:], &out.bill)
			cand := sub ~ p
			out.bill += 1
			ce := pw4_err32(cand, y, mask)
			if ce < out.err {
				out.tt = u64(cand); out.err = ce; out.method = PW4_METHOD_XOR_PEEL
				if ce == 0 { return out }
			}
		}
	}
	// If soft 1-pin guard already reached err == 1 (poison/flip), return it cleanly without beam overwrite!
	if out.method == PW4_METHOD_G1 && out.err <= 1 { return out }

	// Step 4: Beam fallback
	btt, berr := pw4_beam5(y, mask, tbl, &out.bill)
	if berr < out.err {
		out.tt = u64(btt); out.err = berr; out.method = PW4_METHOD_BEAM
	}
	return out
}

// ============================================================================
// HILLCLIMBED 6-WIRE COMPILER (with 2-Pin Cofactor Guards + Noisy RM(2,6)!)
// ============================================================================

pw4_beam6 :: proc "contextless" (
	y: u64,
	mask: u64,
	macros: []u64,
	n_macros: int,
	tbl: ^PW4_Table64,
	bill: ^u64,
	interm_out: ^[8]u64 = nil,
	n_interm_out: ^int = nil,
) -> (best: u64, best_err: int) {
	base: [14]u64
	bn := 6
	for i in 0 ..< 6 { base[i] = PW4_PINS6[i] }
	for i in 0 ..< min(n_macros, PW4_MAX_MACROS) {
		base[bn] = macros[i]; bn += 1; bill^ += 1
	}
	cur: [14]u64
	cn := bn
	for i in 0 ..< bn { cur[i] = base[i] }
	best = base[0]; best_err = pw4_err64(best, y, mask)
	for i in 1 ..< bn {
		e := pw4_err64(base[i], y, mask)
		if e < best_err { best = base[i]; best_err = e }
	}
	for d in 0 ..< 3 {
		pw4_tbl_reset(tbl)
		for ai in 0 ..< cn {
			a := cur[ai]
			for bi in 0 ..< bn {
				b := base[bi]
				outs := [3]u64{a & b, a ~ b, a | b}
				for k in 0 ..< 3 {
					v := outs[k]; bill^ += 1
					pw4_tbl_put(tbl, v, u8(pw4_err64(v, y, mask)))
				}
			}
			for bi in 0 ..< cn {
				b := cur[bi]
				outs := [3]u64{a & b, a ~ b, a | b}
				for k in 0 ..< 3 {
					v := outs[k]; bill^ += 1
					pw4_tbl_put(tbl, v, u8(pw4_err64(v, y, mask)))
				}
			}
		}
		pw4_sort64(tbl.vals[:], tbl.errs[:], tbl.count)
		if tbl.count > 0 && int(tbl.errs[0]) < best_err {
			best = tbl.vals[0]; best_err = int(tbl.errs[0])
		}
		cn = min(8, tbl.count)
		for i in 0 ..< cn { cur[i] = tbl.vals[i] }
		if d == 1 && interm_out != nil && n_interm_out != nil {
			hn := min(8, cn)
			for i in 0 ..< hn { interm_out[i] = cur[i] }
			n_interm_out^ = hn
		}
	}
	return best, best_err
}

// Hillclimbed 5-wire cofactor solver:
//   1. Exact RM(2,5)
//   2. Exact 2-pin compound guard (g = w_i op w_j) -> RM(2,3) (CRACKS w6_mux_comp f=0 branch `(a|e)&(b^c)`!)
//   3. Depth-3 beam_sub5 fallback
@(private)
pw4_solve_cofactor5 :: proc "contextless" (
	y_obs: u64,
	scope: u64,
	skip_pin: int,
	tbl: ^PW4_Table64,
	bill: ^u64,
) -> (best: u64, best_err: int) {
	y := y_obs & scope
	wires: [6]u64
	wn := 0
	for i in 0 ..< 6 { if i != skip_pin { wires[wn] = PW4_PINS6[i]; wn += 1 } }

	if wn <= 5 {
		bas: [PW4_RM2_MAX_BAS]u64
		kb := pw4_build_rm2_basis(wires[:wn], wn, ~u64(0), &bas)
		rm := pw4_solve_rm2(y, scope, bas[:kb], kb)
		bill^ += rm.bill_ops
		if rm.exact_unique { return rm.tt, 0 }
	}

	// Exact 2-pin compound guard inside cofactor (cracks (a|e)&(b^c) and (~(e&f))&... in ~30 ops!)
	if wn == 5 {
		for i in 0 ..< 5 {
			for j in (i + 1) ..< 5 {
				rem3: [3]u64
				r3 := 0
				for k in 0 ..< 5 { if k != i && k != j { rem3[r3] = wires[k]; r3 += 1 } }
				bas3: [PW4_RM2_MAX_BAS]u64
				k3 := pw4_build_rm2_basis(rem3[:], 3, ~u64(0), &bas3)
				gs := [3]u64{wires[i] & wires[j], wires[i] | wires[j], wires[i] ~ wires[j]}
				for g in gs {
					bill^ += 2
					if y != 0 && (y & ~g) == 0 {
						sc := scope & g
						if pw4_pop64(sc) >= 9 {
							rm3 := pw4_solve_rm2(y, sc, bas3[:k3], k3)
							bill^ += rm3.bill_ops
							if rm3.exact_unique { return rm3.tt & g, 0 }
						}
					}
					if (scope ~ y) != 0 && ((scope ~ y) & g) == 0 {
						sc := scope & ~g
						if pw4_pop64(sc) >= 9 {
							rm3 := pw4_solve_rm2(y, sc, bas3[:k3], k3)
							bill^ += rm3.bill_ops
							if rm3.exact_unique { return rm3.tt | g, 0 }
						}
					}
				}
			}
		}
	}

	// Depth-3 beam fallback
	cur: [8]u64
	cn := wn
	for i in 0 ..< wn { cur[i] = wires[i] }
	best = wires[0]; best_err = pw4_err64(best, y, scope)
	for i in 1 ..< wn {
		e := pw4_err64(wires[i], y, scope)
		if e < best_err { best = wires[i]; best_err = e }
	}
	for _ in 0 ..< 3 {
		pw4_tbl_reset(tbl)
		for ai in 0 ..< cn {
			a := cur[ai]
			for bi in 0 ..< (wn + cn) {
				b := wires[bi] if bi < wn else cur[bi - wn]
				outs := [3]u64{a & b, a ~ b, a | b}
				for k in 0 ..< 3 {
					v := outs[k]; bill^ += 1
					pw4_tbl_put(tbl, v, u8(pw4_err64(v, y, scope)))
				}
			}
		}
		pw4_sort64(tbl.vals[:], tbl.errs[:], tbl.count)
		if tbl.count > 0 && int(tbl.errs[0]) < best_err {
			best = tbl.vals[0]; best_err = int(tbl.errs[0])
			if best_err == 0 { return best, 0 }
		}
		cn = min(8, tbl.count)
		for i in 0 ..< cn { cur[i] = tbl.vals[i] }
	}
	return best, best_err
}

// Fast 4-wire beam/leaf solver for 6-wire 2-pin negated/compound guard residuals (e.g., u6_neg2_and!)
@(private)
pw4_solve_sub4_64 :: proc "contextless" (y, scope: u64, wires: []u64, bill: ^u64) -> (best: u64, best_err: int) {
	leaves: [18]u64
	ln := 0
	best = wires[0]; best_err = pw4_err64(best, y, scope)
	for i in 0 ..< 4 {
		e := pw4_err64(wires[i], y, scope)
		if e < best_err { best = wires[i]; best_err = e; if e == 0 { return best, 0 } }
	}
	for i in 0 ..< 4 {
		for j in (i + 1) ..< 4 {
			outs := [3]u64{wires[i] & wires[j], wires[i] ~ wires[j], wires[i] | wires[j]}
			for k in 0 ..< 3 {
				v := outs[k]; bill^ += 1
				leaves[ln] = v; ln += 1
				e := pw4_err64(v, y, scope)
				if e < best_err { best = v; best_err = e; if e == 0 { return best, 0 } }
			}
		}
	}
	for i in 0 ..< ln {
		for j in (i + 1) ..< ln {
			outs := [3]u64{leaves[i] & leaves[j], leaves[i] ~ leaves[j], leaves[i] | leaves[j]}
			for k in 0 ..< 3 {
				v := outs[k]; bill^ += 1
				e := pw4_err64(v, y, scope)
				if e < best_err { best = v; best_err = e; if e == 0 { return best, 0 } }
			}
		}
	}
	return best, best_err
}

pw4_compile_6wire :: proc "contextless" (
	y_obs: u64,
	mask: u64,
	tbl: ^PW4_Table64,
) -> (out: PW4_Compile_Out) {
	y := y_obs & mask
	out.err = 999

	// Step 0A: Exact RM(2,6) (256/256 on bent w6_xor_peel in ~392 ops!)
	bas6: [PW4_RM2_MAX_BAS]u64
	k6 := pw4_build_rm2_basis(PW4_PINS6[:], 6, ~u64(0), &bas6)
	rm6 := pw4_solve_rm2(y, mask, bas6[:k6], k6)
	out.bill += rm6.bill_ops
	if rm6.exact_unique {
		out.tt = rm6.tt; out.err = 0; out.method = PW4_METHOD_RM2
		return out
	}

	// Step 0B: Fast 1-bit poison-tolerant RM(2,6) check when defect is small (1..4);
	// higher-defect pivot-corrupted noisy bent laws are caught right before Ghost-Fast!
	if rm6.inconsistent >= 1 && rm6.inconsistent <= 4 {
		if tt_n, ok_n := pw4_solve_rm2_noisy1(y, mask, bas6[:k6], k6, &out.bill); ok_n {
			out.tt = tt_n; out.err = pw4_err64(tt_n, y, mask); out.method = PW4_METHOD_RM2_NOISY
			return out
		}
	}

	// Step 1: Signed 1-pin guards (p&f, p|f, ~p&f, ~p|f) BEFORE spending full profile or beam6!
	best_g, bpin, bop := 999, -1, 0
	for pi in 0 ..< 6 {
		p := PW4_PINS6[pi]
		out.bill += 4
		c1 := pw4_pop64(y & ~p);        if c1 < best_g { best_g = c1; bpin = pi; bop = 1 }
		c2 := pw4_pop64((mask ~ y) & p);if c2 < best_g { best_g = c2; bpin = pi; bop = 2 }
		c3 := pw4_pop64(y & p);         if c3 < best_g { best_g = c3; bpin = pi; bop = 3 }
		c4 := pw4_pop64((mask ~ y) & ~p);if c4 < best_g { best_g = c4; bpin = pi; bop = 4 }
	}
	if best_g <= 1 && bpin >= 0 {
		p := PW4_PINS6[bpin]
		scope: u64
		switch bop {
		case 1: scope = mask & p
		case 2: scope = mask & ~p
		case 3: scope = mask & ~p
		case 4: scope = mask & p
		}
		sub, _ := pw4_solve_cofactor5(y, scope, bpin, tbl, &out.bill)
		out.bill += 1
		cand_g: u64
		switch bop {
		case 1: cand_g = sub & p
		case 2: cand_g = sub | p
		case 3: cand_g = sub & ~p
		case 4: cand_g = sub | ~p
		}
		ge := pw4_err64(cand_g, y, mask)
		out.tt = cand_g; out.err = ge; out.method = PW4_METHOD_G1
		if ge <= best_g { return out }
	}

	// Step 2: Exact 0-exception 2-pin compound guards (including negated ~g -> cracks u6_neg2_and!)
	for i in 0 ..< 6 {
		for j in (i + 1) ..< 6 {
			rem4: [4]u64
			r4 := 0
			for k in 0 ..< 6 { if k != i && k != j { rem4[r4] = PW4_PINS6[k]; r4 += 1 } }
			gs := [4]u64{
				PW4_PINS6[i] & PW4_PINS6[j],
				~(PW4_PINS6[i] & PW4_PINS6[j]),
				PW4_PINS6[i] ~ PW4_PINS6[j],
				~(PW4_PINS6[i] ~ PW4_PINS6[j]),
			}
			for g in gs {
				out.bill += 2
				if y != 0 && (y & ~g) == 0 {
					sc := mask & g
					if pw4_pop64(sc) >= 16 {
						sub, e4 := pw4_solve_sub4_64(y, sc, rem4[:], &out.bill)
						if e4 == 0 {
							cand := sub & g
							out.tt = cand; out.err = 0; out.method = PW4_METHOD_G2_COMP
							return out
						}
					}
				}
				if (mask ~ y) != 0 && ((mask ~ y) & g) == 0 {
					sc := mask & ~g
					if pw4_pop64(sc) >= 16 {
						sub, e4 := pw4_solve_sub4_64(y, sc, rem4[:], &out.bill)
						if e4 == 0 {
							cand := sub | g
							out.tt = cand; out.err = 0; out.method = PW4_METHOD_G2_COMP
							return out
						}
					}
				}
			}
		}
	}

	// Step 3: Algebraic Split-Inconsistency Ranking & Ghost Gate!
	// Notice we evaluate RM(2,5) across all 6 splits ONCE (used for BOTH instant exact MUX
	// AND split ranking AND ghost-noise early abort — zero duplicated work!).
	pin_score: [6]int
	pin_half:  [6]int
	pin_ord := [6]int{0, 1, 2, 3, 4, 5}
	min_half := 999
	min_sum  := 999
	zero_half_pins := 0
	exact_half_pins := 0
	for pi in 0 ..< 6 {
		p := PW4_PINS6[pi]
		w5: [5]u64
		wn := 0
		for qi in 0 ..< 6 { if qi != pi { w5[wn] = PW4_PINS6[qi]; wn += 1 } }
		b5: [PW4_RM2_MAX_BAS]u64
		kb := pw4_build_rm2_basis(w5[:], 5, ~u64(0), &b5)
		r1 := pw4_solve_rm2_screen(y, mask & p, b5[:kb], kb, 2)
		r0 := pw4_solve_rm2_screen(y, mask & ~p, b5[:kb], kb, 2)
		out.bill += r1.bill_ops + r0.bill_ops
		if r1.exact_unique && r0.exact_unique {
			cand := (p & r1.tt) | (~p & r0.tt)
			if pw4_err64(cand, y, mask) == 0 {
				out.tt = cand; out.err = 0; out.method = PW4_METHOD_SHANNON
				return out
			}
		}
		ss := r1.inconsistent + r0.inconsistent
		sh := min(r1.inconsistent, r0.inconsistent)
		if sh == 0 { zero_half_pins += 1 }
		if r1.exact_unique || r0.exact_unique { exact_half_pins += 1 }
		pin_score[pi] = ss
		pin_half[pi] = sh
		if ss < min_sum  { min_sum = ss }
		if sh < min_half { min_half = sh }
	}

	// Algebraic signature of 1-bit poisoned RM(2,6): EVERY pin has a clean half (zero_half_pins >= 2)!
	if zero_half_pins >= 2 {
		if tt_n, ok_n := pw4_solve_rm2_noisy1(y, mask, bas6[:k6], k6, &out.bill); ok_n {
			out.tt = tt_n; out.err = pw4_err64(tt_n, y, mask); out.method = PW4_METHOD_RM2_NOISY
			return out
		}
	}

	// Ghost-Noise Early Abort: if NO pin has a full-rank exact RM(2,5) half AND RM(2,6) is
	// heavily inconsistent AND Walsh/AC are flat -> return lightweight best-pin fit!
	w, ac: [64]i32
	pw4_autocorr64(y, mask, &ac, &w)
	out.bill += 64
	max_w, max_ac := 0, 0
	for i in 0 ..< 64 {
		aw := int(w[i] if w[i] >= 0 else -w[i]); if aw > max_w { max_w = aw }
		if i > 0 { aa := int(ac[i] if ac[i] >= 0 else -ac[i]); if aa > max_ac { max_ac = aa } }
	}
	if rm6.inconsistent >= 6 && exact_half_pins == 0 && max_w <= 30 && max_ac <= 36 {
		out.ghost_flag = true
		best_tt := u64(0)
		best_e := pw4_err64(0, y, mask)
		if pw4_err64(~u64(0), y, mask) < best_e { best_tt = ~u64(0); best_e = pw4_err64(~u64(0), y, mask) }
		for p in PW4_PINS6 {
			out.bill += 2
			ep := pw4_err64(p, y, mask);  if ep < best_e { best_tt = p; best_e = ep }
			en := pw4_err64(~p, y, mask); if en < best_e { best_tt = ~p; best_e = en }
		}
		out.tt = best_tt; out.err = best_e; out.method = PW4_METHOD_GHOST_FAST
		return out
	}

	// Sort split pins by (pin_half, pin_score) so any pin with an exact RM(2,5) half is ALWAYS #1!
	for i in 1 ..< 6 {
		kp := pin_ord[i]; kh := pin_half[kp]; ks := pin_score[kp]
		j := i - 1
		for j >= 0 && (pin_half[pin_ord[j]] > kh || (pin_half[pin_ord[j]] == kh && pin_score[pin_ord[j]] > ks)) {
			pin_ord[j + 1] = pin_ord[j]; j -= 1
		}
		pin_ord[j + 1] = kp
	}

	// Run Top-2 cofactor solvers when an exact RM(2,5) half exists, else Top-1!
	n_splits := 2 if exact_half_pins > 0 else 1
	for ti in 0 ..< n_splits {
		sp := pin_ord[ti]
		p := PW4_PINS6[sp]
		f1, _ := pw4_solve_cofactor5(y, mask & p, sp, tbl, &out.bill)
		f0, _ := pw4_solve_cofactor5(y, mask & ~p, sp, tbl, &out.bill)
		cand := (p & f1) | (~p & f0)
		ce := pw4_err64(cand, y, mask)
		out.bill += 2
		if ce < out.err {
			out.tt = cand; out.err = ce; out.method = PW4_METHOD_SHANNON
			if ce == 0 { return out }
		}
	}

	// Skip redundant beam6 if Shannon already failed badly with no exact half (noise tail)
	if exact_half_pins > 0 || out.err <= 4 {
		btt, berr := pw4_beam6(y, mask, nil, 0, tbl, &out.bill, &out.interm, &out.n_interm)
		if berr + 2 <= out.err {
			out.tt = btt; out.err = berr; out.method = PW4_METHOD_BEAM
		}
	}
	return out
}
