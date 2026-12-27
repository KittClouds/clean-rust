package phantomwing_a002

// ============================================================================
// C2: Unified Algebraic-Guided 5-Wire & 6-Wire Shadow Compilers
//   - Direct RM(2, n) exact solver (cracks bent/quadratic laws in ~22 ops!)
//   - 1-pin signed guards + nested 2-level guards (cracks sealed_chain_xor!)
//   - 2-pin compound guards p&q / p|q / p^q (cracks sealed_mux_or, sealed_maj3_gated!)
//   - Spectral-ranked Top-2 Shannon Cofactor with RM(2, 5) tried BEFORE beam_sub5!
//   - Honest anytime gate-bill ledger (every RM2 row-op & gate billed!).
// Zero floats, zero `do`, zero `/` or `%`, zero warm heap allocations.
// ============================================================================

PW3_METHOD_RM2        :: u8(1)
PW3_METHOD_G1         :: u8(2)
PW3_METHOD_G1_NESTED  :: u8(3)
PW3_METHOD_G2_COMP    :: u8(4)
PW3_METHOD_XOR_PEEL   :: u8(5)
PW3_METHOD_SHANNON    :: u8(6)
PW3_METHOD_BEAM       :: u8(7)
PW3_METHOD_GHOST_FAST :: u8(8)

PW3_Compile_Out :: struct {
	tt:         u64,
	err:        int,
	bill:       u64,
	method:     u8,
	ghost_flag: bool,
	n_interm:   int,
	interm:     [8]u64, // Harvested sub-circuits for Wake-Sleep Macro Forge!
}

// Fast 3-wire compact solver (cracks 5-wire nested-guard residual like (a&b)^c on 5-8 obs bits!).
@(private)
pw3_solve_sub3 :: proc "contextless" (
	y: u32,
	scope: u32,
	pins: []u32,
	bill: ^u64,
) -> (best: u32, best_err: int) {
	leaves: [12]u32
	ln := 0
	best = pins[0]
	best_err = pw3_err32(best, y, scope)
	for i in 0 ..< 3 {
		leaves[ln] = pins[i]; ln += 1
		e := pw3_err32(pins[i], y, scope)
		if e < best_err { best = pins[i]; best_err = e }
		if e == 0 { return best, 0 }
	}
	for i in 0 ..< 3 {
		for j in (i + 1) ..< 3 {
			outs := [3]u32{pins[i] & pins[j], pins[i] ~ pins[j], pins[i] | pins[j]}
			for k in 0 ..< 3 {
				v := outs[k]; bill^ += 1
				leaves[ln] = v; ln += 1
				e := pw3_err32(v, y, scope)
				if e < best_err {
					best = v; best_err = e
					if e == 0 { return best, 0 }
				}
			}
		}
	}
	// Depth-2: combine leaf with remaining pin (3 * 9 * 3 = 81 gates max!)
	for i in 3 ..< ln {
		for j in 0 ..< 3 {
			outs := [3]u32{leaves[i] & pins[j], leaves[i] ~ pins[j], leaves[i] | pins[j]}
			for k in 0 ..< 3 {
				v := outs[k]; bill^ += 1
				e := pw3_err32(v, y, scope)
				if e < best_err {
					best = v; best_err = e
					if e == 0 { return best, 0 }
				}
			}
		}
	}
	return best, best_err
}

// Compact 4-wire leaf-pair solver (parity with a001 compact/soft on 5-wire residuals).
@(private)
pw3_solve_sub4 :: proc "contextless" (
	y: u32,
	scope: u32,
	pins: []u32,
	bill: ^u64,
) -> (best: u32, best_err: int) {
	leaves: [18]u32
	ln := 0
	best = pins[0]
	best_err = pw3_err32(best, y, scope)
	for i in 0 ..< 4 {
		e := pw3_err32(pins[i], y, scope)
		if e < best_err { best = pins[i]; best_err = e; if e == 0 { return best, 0 } }
	}
	for i in 0 ..< 4 {
		for j in (i + 1) ..< 4 {
			outs := [3]u32{pins[i] & pins[j], pins[i] ~ pins[j], pins[i] | pins[j]}
			for k in 0 ..< 3 {
				v := outs[k]; bill^ += 1
				leaves[ln] = v; ln += 1
				e := pw3_err32(v, y, scope)
				if e < best_err { best = v; best_err = e; if e == 0 { return best, 0 } }
			}
		}
	}
	for i in 0 ..< ln {
		for j in (i + 1) ..< ln {
			outs := [3]u32{leaves[i] & leaves[j], leaves[i] ~ leaves[j], leaves[i] | leaves[j]}
			for k in 0 ..< 3 {
				v := outs[k]; bill^ += 1
				e := pw3_err32(v, y, scope)
				if e < best_err { best = v; best_err = e; if e == 0 { return best, 0 } }
			}
		}
	}
	return best, best_err
}

// Fast 5-wire depth-3 beam fallback (used only when algebraic/guard screens don't hit err==0).
pw3_beam5 :: proc "contextless" (
	y: u32,
	mask: u32,
	tbl: ^PW3_Table64,
	bill: ^u64,
) -> (best: u32, best_err: int) {
	cur: [8]u64
	cn := 5
	for i in 0 ..< 5 { cur[i] = u64(PW3_PINS5[i]) }
	best = PW3_PINS5[0]
	best_err = pw3_err32(best, y, mask)
	for i in 1 ..< 5 {
		e := pw3_err32(PW3_PINS5[i], y, mask)
		if e < best_err { best = PW3_PINS5[i]; best_err = e }
	}
	for _ in 0 ..< 3 {
		pw3_tbl_reset(tbl)
		for ai in 0 ..< cn {
			a := u32(cur[ai])
			for bi in 0 ..< (5 + cn) {
				b := PW3_PINS5[bi] if bi < 5 else u32(cur[bi - 5])
				outs := [3]u32{a & b, a ~ b, a | b}
				for k in 0 ..< 3 {
					v := outs[k]; bill^ += 1
					pw3_tbl_put(tbl, u64(v), u8(pw3_err32(v, y, mask)))
				}
			}
		}
		pw3_sort64(tbl.vals[:], tbl.errs[:], tbl.count)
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
// PHANTOMWING V3 5-WIRE ALGEBRAIC COMPILER (targets all 13 a001 families!)
// ============================================================================
pw3_compile_5wire :: proc "contextless" (
	y_obs: u32,
	mask: u32,
	tbl: ^PW3_Table64,
) -> (out: PW3_Compile_Out) {
	y := y_obs & mask
	out.err = 999

	// Step 0: Direct RM(2,5) exact check (16 basis vectors vs 24 obs bits -> 8 parity checks!).
	pins5_64: [5]u64
	for i in 0 ..< 5 { pins5_64[i] = u64(PW3_PINS5[i]) }
	bas5: [PW3_RM2_MAX_BAS]u64
	k5 := pw3_build_rm2_basis(pins5_64[:], 5, 0xFFFF_FFFF, &bas5)
	rm5 := pw3_solve_rm2(u64(y), u64(mask), bas5[:k5], k5)
	out.bill += rm5.bill_ops
	if rm5.exact_unique {
		out.tt = rm5.tt & 0xFFFF_FFFF
		out.err = 0
		out.method = PW3_METHOD_RM2
		return out
	}

	// Step 1: Soft 1-pin AND/OR guards (<= 1 exception tolerates poison/flip!).
	best0, best1, bpin, bop := 999, 999, -1, 0
	for pi in 0 ..< 5 {
		p := PW3_PINS5[pi]
		out.bill += 2
		ea := pw3_pop32(y & ~p)
		if ea < best0 { best1 = best0; best0 = ea; bpin = pi; bop = 1 } else if ea < best1 { best1 = ea }
		eo := pw3_pop32((mask ~ y) & p)
		if eo < best0 { best1 = best0; best0 = eo; bpin = pi; bop = 2 } else if eo < best1 { best1 = eo }
	}
	if best0 <= 1 && best0 < best1 && bpin >= 0 {
		p := PW3_PINS5[bpin]
		scope := (mask & p) if bop == 1 else (mask & ~p)
		rem4: [4]u32
		rem4_64: [4]u64
		rn := 0
		for i in 0 ..< 5 {
			if i != bpin { rem4[rn] = PW3_PINS5[i]; rem4_64[rn] = u64(PW3_PINS5[i]); rn += 1 }
		}

		// Try RM(2,4) on clean 0-exception scope first (11 basis vs ~12 obs bits)
		if best0 == 0 {
			bas4: [PW3_RM2_MAX_BAS]u64
			k4 := pw3_build_rm2_basis(rem4_64[:], 4, 0xFFFF_FFFF, &bas4)
			rm4 := pw3_solve_rm2(u64(y), u64(scope), bas4[:k4], k4)
			out.bill += rm4.bill_ops
			if rm4.exact_unique {
				cand := (u32(rm4.tt) & p) if bop == 1 else (u32(rm4.tt) | p)
				out.tt = u64(cand)
				out.err = pw3_err32(cand, y, mask)
				out.method = PW3_METHOD_G1
				if out.err == 0 { return out }
			}
			// Nested 2nd 1-pin guard (cracks sealed_chain_xor = (((a&b)^c)|d)&e!)
			for qi in 0 ..< 4 {
				q := rem4[qi]
				out.bill += 2
				y_sc := y & scope
				ny_sc := (scope ~ y_sc) & scope
				c2_and := (y_sc != 0 && (y_sc & ~q) == 0)
				c2_or  := (ny_sc != 0 && (ny_sc & q) == 0)
				if c2_and || c2_or {
					sc2 := (scope & q) if c2_and else (scope & ~q)
					if pw3_pop32(sc2) >= 4 {
						rem3: [3]u32
						r3 := 0
						for j in 0 ..< 4 {
							if j != qi { rem3[r3] = rem4[j]; r3 += 1 }
						}
						sub3, e3 := pw3_solve_sub3(y, sc2, rem3[:], &out.bill)
						if e3 == 0 {
							mid := (sub3 & q) if c2_and else (sub3 | q)
							cand := (mid & p) if bop == 1 else (mid | p)
							ce := pw3_err32(cand, y, mask)
							out.bill += 2
							if ce < out.err {
								out.tt = u64(cand)
								out.err = ce
								out.method = PW3_METHOD_G1_NESTED
								if ce == 0 { return out }
							}
						}
					}
				}
			}
		}

		// Standard compact 4-wire leaf-pair residual (handles mixed, dual, poison, flip, unseen_xor_or_and!)
		sub4, _ := pw3_solve_sub4(y, scope, rem4[:], &out.bill)
		out.bill += 1
		cand := (sub4 & p) if bop == 1 else (sub4 | p)
		ce := pw3_err32(cand, y, mask)
		if ce < out.err {
			out.tt = u64(cand)
			out.err = ce
			out.method = PW3_METHOD_G1
			if ce <= best0 { return out }
		}
	}

	// Step 2: 2-Pin Compound Guards (p&q, p|q, p^q) -> RM(2,3) or compact sub3!
	// Cracks sealed_mux_or (... | (d&e)) and sealed_maj3_gated (maj3 & (d^e))!
	for i in 0 ..< 5 {
		for j in (i + 1) ..< 5 {
			rem3: [3]u32
			rem3_64: [3]u64
			r3 := 0
			for k in 0 ..< 5 {
				if k != i && k != j {
					rem3[r3] = PW3_PINS5[k]
					rem3_64[r3] = u64(PW3_PINS5[k])
					r3 += 1
				}
			}
			bas3: [PW3_RM2_MAX_BAS]u64
			k3 := pw3_build_rm2_basis(rem3_64[:], 3, 0xFFFF_FFFF, &bas3)
			gs := [3]u32{PW3_PINS5[i] & PW3_PINS5[j], PW3_PINS5[i] | PW3_PINS5[j], PW3_PINS5[i] ~ PW3_PINS5[j]}
			for gi in 0 ..< 3 {
				g := gs[gi]
				out.bill += 2
				c_and := (y != 0 && (y & ~g) == 0)
				c_or  := ((mask ~ y) != 0 && ((mask ~ y) & g) == 0)
				if c_and {
					sc := mask & g
					if pw3_pop32(sc) >= 8 {
						rm3 := pw3_solve_rm2(u64(y), u64(sc), bas3[:k3], k3)
						out.bill += rm3.bill_ops
						if rm3.exact_unique {
							cand := u32(rm3.tt) & g
							ce := pw3_err32(cand, y, mask)
							if ce < out.err {
								out.tt = u64(cand); out.err = ce; out.method = PW3_METHOD_G2_COMP
								if ce == 0 { return out }
							}
						}
					}
				}
				if c_or {
					sc := mask & ~g
					if pw3_pop32(sc) >= 8 {
						rm3 := pw3_solve_rm2(u64(y), u64(sc), bas3[:k3], k3)
						out.bill += rm3.bill_ops
						if rm3.exact_unique {
							cand := u32(rm3.tt) | g
							ce := pw3_err32(cand, y, mask)
							if ce < out.err {
								out.tt = u64(cand); out.err = ce; out.method = PW3_METHOD_G2_COMP
								if ce == 0 { return out }
							}
						}
					}
				}
			}
		}
	}

	// Step 3: 1-Pin XOR-Peel residual (cracks sealed_neg_parity = ((a|c)&(b^d))^e!)
	half := pw3_pop32(mask)
	for pi in 0 ..< 5 {
		p := PW3_PINS5[pi]
		rem := (y ~ p) & mask
		out.bill += 1
		max_b := 0
		for qi in 0 ..< 5 {
			if qi == pi { continue }
			mq := pw3_pop32((rem ~ PW3_PINS5[qi]) & mask)
			b := (mq << 1) - half
			if b < 0 { b = -b }
			if b > max_b { max_b = b }
		}
		if max_b >= 6 {
			rem4: [4]u32
			rn := 0
			for i in 0 ..< 5 { if i != pi { rem4[rn] = PW3_PINS5[i]; rn += 1 } }
			sub, _ := pw3_solve_sub4(rem, mask, rem4[:], &out.bill)
			cand := sub ~ p
			out.bill += 1
			ce := pw3_err32(cand, y, mask)
			if ce < out.err {
				out.tt = u64(cand); out.err = ce; out.method = PW3_METHOD_XOR_PEEL
				if ce == 0 { return out }
			}
		}
	}

	// Step 4: Beam fallback only if still imperfect.
	btt, berr := pw3_beam5(y, mask, tbl, &out.bill)
	if berr < out.err {
		out.tt = u64(btt)
		out.err = berr
		out.method = PW3_METHOD_BEAM
	}
	return out
}

// ============================================================================
// 6-WIRE ENGINE (Beam + Cofactor Beam + Unified Algebraic V3 Compiler)
// ============================================================================

pw3_beam6 :: proc "contextless" (
	y: u64,
	mask: u64,
	macros: []u64,
	n_macros: int,
	tbl: ^PW3_Table64,
	bill: ^u64,
	interm_out: ^[8]u64 = nil,
	n_interm_out: ^int = nil,
	comm_out: ^[16]u64 = nil,
	comm_n: ^int = nil,
) -> (best: u64, best_err: int) {
	base: [14]u64
	bn := 6
	for i in 0 ..< 6 { base[i] = PW3_PINS6[i] }
	for i in 0 ..< min(n_macros, PW3_MAX_MACROS) {
		base[bn] = macros[i]
		bn += 1
		bill^ += 1 // explicit macro rent
	}
	cur: [14]u64
	cn := bn
	for i in 0 ..< bn { cur[i] = base[i] }
	best = base[0]
	best_err = pw3_err64(best, y, mask)
	for i in 1 ..< bn {
		e := pw3_err64(base[i], y, mask)
		if e < best_err { best = base[i]; best_err = e }
	}

	for d in 0 ..< 3 {
		pw3_tbl_reset(tbl)
		for ai in 0 ..< cn {
			a := cur[ai]
			for bi in 0 ..< bn {
				b := base[bi]
				outs := [3]u64{a & b, a ~ b, a | b}
				for k in 0 ..< 3 {
					v := outs[k]; bill^ += 1
					pw3_tbl_put(tbl, v, u8(pw3_err64(v, y, mask)))
				}
			}
			for bi in 0 ..< cn {
				b := cur[bi]
				outs := [3]u64{a & b, a ~ b, a | b}
				for k in 0 ..< 3 {
					v := outs[k]; bill^ += 1
					pw3_tbl_put(tbl, v, u8(pw3_err64(v, y, mask)))
				}
			}
		}
		pw3_sort64(tbl.vals[:], tbl.errs[:], tbl.count)
		if tbl.count > 0 && int(tbl.errs[0]) < best_err {
			best = tbl.vals[0]; best_err = int(tbl.errs[0])
		}
		cn = min(8, tbl.count)
		for i in 0 ..< cn { cur[i] = tbl.vals[i] }
		// Harvest depth-1/depth-2 mid-circuit candidates for autonomous macro mining!
		if d == 1 && interm_out != nil && n_interm_out != nil {
			hn := min(8, cn)
			for i in 0 ..< hn { interm_out[i] = cur[i] }
			n_interm_out^ = hn
		}
	}

	if comm_out != nil && comm_n != nil {
		kn := 0
		unobs := ~mask
		for i in 0 ..< min(tbl.count, 128) {
			if int(tbl.errs[i]) > best_err + 1 { break }
			v := tbl.vals[i]
			dup := false
			for j in 0 ..< kn {
				if ((comm_out[j] ~ v) & unobs) == 0 { dup = true; break }
			}
			if !dup {
				comm_out[kn] = v
				kn += 1
				if kn == 16 { break }
			}
		}
		comm_n^ = kn
	}
	return best, best_err
}

@(private)
pw3_beam_sub5 :: proc "contextless" (
	target_y: u64,
	scope: u64,
	skip_pin: int,
	tbl: ^PW3_Table64,
	bill: ^u64,
) -> (best: u64, best_err: int) {
	wires: [6]u64
	wn := 0
	for i in 0 ..< 6 {
		if i != skip_pin { wires[wn] = PW3_PINS6[i]; wn += 1 }
	}
	// First check RM(2, wn) on this cofactor scope!
	// Cracks BOTH branches of w6_maj3_mux AND f=1 branch of w6_mux_comp in ~16 ops!
	if wn <= 5 {
		bas: [PW3_RM2_MAX_BAS]u64
		kb := pw3_build_rm2_basis(wires[:wn], wn, ~u64(0), &bas)
		rm := pw3_solve_rm2(target_y, scope, bas[:kb], kb)
		bill^ += rm.bill_ops
		if rm.exact_unique {
			return rm.tt, 0
		}
	}

	cur: [8]u64
	cn := wn
	for i in 0 ..< wn { cur[i] = wires[i] }
	best = wires[0]
	best_err = pw3_err64(best, target_y, scope)
	for i in 1 ..< wn {
		e := pw3_err64(wires[i], target_y, scope)
		if e < best_err { best = wires[i]; best_err = e }
	}
	for _ in 0 ..< 3 {
		pw3_tbl_reset(tbl)
		for ai in 0 ..< cn {
			a := cur[ai]
			for bi in 0 ..< (wn + cn) {
				b := wires[bi] if bi < wn else cur[bi - wn]
				outs := [3]u64{a & b, a ~ b, a | b}
				for k in 0 ..< 3 {
					v := outs[k]; bill^ += 1
					pw3_tbl_put(tbl, v, u8(pw3_err64(v, target_y, scope)))
				}
			}
		}
		pw3_sort64(tbl.vals[:], tbl.errs[:], tbl.count)
		if tbl.count > 0 && int(tbl.errs[0]) < best_err {
			best = tbl.vals[0]; best_err = int(tbl.errs[0])
			if best_err == 0 { return best, 0 }
		}
		cn = min(8, tbl.count)
		for i in 0 ..< cn { cur[i] = tbl.vals[i] }
	}
	return best, best_err
}

// ============================================================================
// PHANTOMWING V3 6-WIRE ALGEBRAIC-SPECTRAL COMPILER
//   - Solves w6_xor_peel (bent!) 100% via Step 0 RM(2,6)
//   - Solves w6_neg_guard & w6_deep_and via Step 1 Signed 1-Pin Guards
//   - Solves w6_maj3_mux & w6_mux_comp via Step 3 Top-2 Ranked Shannon + RM(2,5)
//   - Aborts random noise cleanly via Joint Algebraic-Spectral Ghost Gate (~10x bill drop!)
// ============================================================================
pw3_compile_6wire :: proc "contextless" (
	y_obs: u64,
	mask: u64,
	tbl: ^PW3_Table64,
) -> (out: PW3_Compile_Out) {
	y := y_obs & mask
	// Step 0: Direct RM(2,6) exact check (22 basis vs 48 obs bits -> 26 parity checks!).
	bas6: [PW3_RM2_MAX_BAS]u64
	k6 := pw3_build_rm2_basis(PW3_PINS6[:], 6, ~u64(0), &bas6)
	rm6 := pw3_solve_rm2(y, mask, bas6[:k6], k6)
	out.bill += rm6.bill_ops
	if rm6.exact_unique {
		out.tt = rm6.tt
		out.err = 0
		out.method = PW3_METHOD_RM2
		return out
	}

	// Joint Algebraic-Spectral Profile (fixes v2 flat-Walsh bug!).
	prof := pw3_profile_law6(y, mask)
	out.bill += 64 // honest WHT+AC cost
	out.ghost_flag = prof.v3_ghost_noise

	// Step 1: Signed 1-pin guards (p&f, p|f, ~p&f, ~p|f) BEFORE spending beam6!
	best_g, bpin, bop := 999, -1, 0
	for pi in 0 ..< 6 {
		p := PW3_PINS6[pi]
		out.bill += 4
		c1 := pw3_pop64(y & ~p)
		if c1 < best_g { best_g = c1; bpin = pi; bop = 1 }
		c2 := pw3_pop64((mask ~ y) & p)
		if c2 < best_g { best_g = c2; bpin = pi; bop = 2 }
		c3 := pw3_pop64(y & p)
		if c3 < best_g { best_g = c3; bpin = pi; bop = 3 }
		c4 := pw3_pop64((mask ~ y) & ~p)
		if c4 < best_g { best_g = c4; bpin = pi; bop = 4 }
	}
	if best_g <= 1 && bpin >= 0 {
		p := PW3_PINS6[bpin]
		scope: u64
		switch bop {
		case 1: scope = mask & p
		case 2: scope = mask & ~p
		case 3: scope = mask & ~p
		case 4: scope = mask & p
		}
		sub, _ := pw3_beam_sub5(y, scope, bpin, tbl, &out.bill)
		out.bill += 1
		cand_g: u64
		switch bop {
		case 1: cand_g = sub & p
		case 2: cand_g = sub | p
		case 3: cand_g = sub & ~p
		case 4: cand_g = sub | ~p
		}
		ge := pw3_err64(cand_g, y, mask)
		out.tt = cand_g
		out.err = ge
		out.method = PW3_METHOD_G1
		if ge <= best_g { return out }
	}

	// Step 2: Early Ghost-Noise Fast Path (avoids 11,250-gate explosion on w6_random!).
	if prof.v3_ghost_noise {
		btt, berr := pw3_beam6(y, mask, nil, 0, tbl, &out.bill)
		out.tt = btt
		out.err = berr
		out.method = PW3_METHOD_GHOST_FAST
		return out
	}

	// Baseline beam6 incumbent (if Step 1 didn't already return).
	btt, berr := pw3_beam6(y, mask, nil, 0, tbl, &out.bill, &out.interm, &out.n_interm)
	if out.method == 0 || berr < out.err {
		out.tt = btt
		out.err = berr
		out.method = PW3_METHOD_BEAM
	}
	if out.err == 0 { return out }

	// Step 3: Algebraic-Ranked Shannon Cofactor Split!
	// Rank pins by exact RM(2,5) inconsistency drop across the two halves!
	// If a split pin makes EITHER half exact RM(2,5) (w6_maj3_mux, w6_mux_comp!), it shoots straight to rank #1!
	pin_score: [6]int
	pin_ord := [6]int{0, 1, 2, 3, 4, 5}
	for pi in 0 ..< 6 {
		p := PW3_PINS6[pi]
		w5: [5]u64
		wn := 0
		for qi in 0 ..< 6 { if qi != pi { w5[wn] = PW3_PINS6[qi]; wn += 1 } }
		b5: [PW3_RM2_MAX_BAS]u64
		kb := pw3_build_rm2_basis(w5[:], 5, ~u64(0), &b5)
		r1 := pw3_solve_rm2(y, mask & p, b5[:kb], kb)
		r0 := pw3_solve_rm2(y, mask & ~p, b5[:kb], kb)
		out.bill += r1.bill_ops + r0.bill_ops
		// Instant 0-beam exact solution if BOTH halves are RM(2,5) (e.g., w6_maj3_mux!)
		if r1.exact_unique && r0.exact_unique {
			cand := (p & r1.tt) | (~p & r0.tt)
			ce := pw3_err64(cand, y, mask)
			out.bill += 2
			if ce == 0 {
				out.tt = cand
				out.err = 0
				out.method = PW3_METHOD_SHANNON
				return out
			}
		}
		pin_score[pi] = r1.inconsistent + r0.inconsistent
	}
	for i in 1 ..< 6 {
		kp := pin_ord[i]; ks := pin_score[kp]
		j := i - 1
		for j >= 0 && pin_score[pin_ord[j]] > ks {
			pin_ord[j + 1] = pin_ord[j]; j -= 1
		}
		pin_ord[j + 1] = kp
	}

	// Only run full cofactor beam on top-2 algebraically-ranked pins (cuts worst-case bill 3x!).
	for ti in 0 ..< 2 {
		sp := pin_ord[ti]
		p := PW3_PINS6[sp]
		f1, _ := pw3_beam_sub5(y, mask & p, sp, tbl, &out.bill)
		f0, _ := pw3_beam_sub5(y, mask & ~p, sp, tbl, &out.bill)
		cand := (p & f1) | (~p & f0)
		ce := pw3_err64(cand, y, mask)
		out.bill += 2
		if ce + 2 <= out.err || ce == 0 {
			out.tt = cand
			out.err = ce
			out.method = PW3_METHOD_SHANNON
			if ce == 0 { return out }
		}
	}

	return out
}
