package abyss_a002

// ── AB2-01 & AB2-02 · The Third Knock, Hollow Crown & Model B Silent-Swap Guard ──
// Zero floats. Exhaustive 1/2/3-substitution & erasure census over ternary codes,
// exact integer Plotkin bound proof for (n=5, d=4, q=3), Model A vs Model B split,
// silent-swap catch on uniform +1, signed binary-bit bisection, and Q16 curvature probe.

Code_Err_Row :: struct {
	tot:          int,
	ok:           int,
	unknown:      int,
	silent_wrong: int,
}

Code_Audit_Report :: struct {
	name:            string,
	n:               int,
	m:               int,
	d_min:           int,
	total_space:     int,
	hollow:          int,
	ball_collisions: int,
	err1:            Code_Err_Row,
	err2:            Code_Err_Row,
	err3:            Code_Err_Row,
	erasure_k:       int,
	erasure_ok:      int,
	erasure_tot:     int,
}

ModelB_Result :: struct {
	n_units:          int,
	n_swaps:          int,
	uniform_plus1_ok: bool, // TRUE on broken swap -> SILENT FALSE PASS caught!
	signed_caught:    bool,
	isolated_ok:      bool,
	recovered_ok:     bool,
	verify_rounds:    int, // fast path: ceil(log2 N) rounds!
	bisect_fwd:       int,
	bisect_w_touch:   int,
	naive_fwd:        int,
	naive_w_touch:    int,
}

AB2_Crown_Report :: struct {
	luz4:             Code_Audit_Report,
	vac4:             Code_Audit_Report,
	paley5:           Code_Audit_Report,
	lin6:             Code_Audit_Report,
	plotkin_m_bound:  int, // exact integer bound <= 6 for (n=5, d=4, q=3)!
	model_a_ok:       bool,
	model_b_16_2:     ModelB_Result,
	curv_relu_m1_q16: i64,
	curv_relu_p1_q16: i64,
	curv_silu_m1_q16: i64,
	curv_silu_p1_q16: i64,
	curv_asym_ok:     bool,
	paley5_tbl:       Hollow_Decoder_Tbl,
	lin6_code:        Knock_Code_64,
	all_ok:           bool,
}

// Exhaustive audit of any ternary code with n <= 6, M <= 9
ab2_audit_ternary_code :: proc "contextless" (
	name: string, cws: []u32, n: int, tbl_out: ^Hollow_Decoder_Tbl,
) -> (rep: Code_Audit_Report) {
	rep.name = name; rep.n = n; rep.m = len(cws)
	space := 1; for _ in 0..<n do space *= 3
	rep.total_space = space

	dmin := 999
	for i in 0..<len(cws) {
		for j := i + 1; j < len(cws); j += 1 {
			d := cw_hamming(cws[i], cws[j], n)
			if d < dmin do dmin = d
		}
	}
	rep.d_min = dmin

	// Build radius-1 acceptance map (exact 729 entries max)
	acc: [729]i8
	for i in 0..<729 do acc[i] = -1
	cols := 0
	for idx in 0..<len(cws) {
		ci := cw_to_b3(cws[idx], n)
		if acc[ci] != -1 do cols += 1
		acc[ci] = i8(idx)
		for pos in 0..<n {
			orig := cw_get(cws[idx], pos)
			for sym in u8(0)..<3 {
				if sym == orig do continue
				mut := (cws[idx] & ~(u32(3) << uint(2 * pos))) | (u32(sym) << uint(2 * pos))
				mi := cw_to_b3(mut, n)
				if acc[mi] != -1 do cols += 1
				acc[mi] = i8(idx)
			}
		}
	}
	rep.ball_collisions = cols
	filled := 0
	for i in 0..<space { if acc[i] != -1 do filled += 1 }
	rep.hollow = space - filled
	if tbl_out != nil {
		tbl_out.n_rounds = u8(n); tbl_out.m_words = u8(len(cws)); tbl_out.d_min = u8(dmin); tbl_out.radius = 1
		for i in 0..<729 do tbl_out.entries[i] = acc[i]
	}

	// Exhaustive 1-, 2-, and 3-substitution census!
	for idx in 0..<len(cws) {
		cw := cws[idx]
		// 1-err
		for p0 in 0..<n {
			o0 := cw_get(cw, p0)
			for s0 in u8(0)..<3 {
				if s0 == o0 do continue
				w := (cw & ~(u32(3) << uint(2*p0))) | (u32(s0) << uint(2*p0))
				d := int(acc[cw_to_b3(w, n)])
				rep.err1.tot += 1
				if d == idx { rep.err1.ok += 1 } else if d == -1 { rep.err1.unknown += 1 } else { rep.err1.silent_wrong += 1 }
			}
		}
		// 2-err
		for p0 in 0..<n {
			o0 := cw_get(cw, p0)
			for p1 := p0 + 1; p1 < n; p1 += 1 {
				o1 := cw_get(cw, p1)
				for s0 in u8(0)..<3 {
					if s0 == o0 do continue
					w0 := (cw & ~(u32(3) << uint(2*p0))) | (u32(s0) << uint(2*p0))
					for s1 in u8(0)..<3 {
						if s1 == o1 do continue
						w1 := (w0 & ~(u32(3) << uint(2*p1))) | (u32(s1) << uint(2*p1))
						d := int(acc[cw_to_b3(w1, n)])
						rep.err2.tot += 1
						if d == idx { rep.err2.ok += 1 } else if d == -1 { rep.err2.unknown += 1 } else { rep.err2.silent_wrong += 1 }
					}
				}
			}
		}
		// 3-err
		for p0 in 0..<n {
			o0 := cw_get(cw, p0)
			for p1 := p0 + 1; p1 < n; p1 += 1 {
				o1 := cw_get(cw, p1)
				for p2 := p1 + 1; p2 < n; p2 += 1 {
					o2 := cw_get(cw, p2)
					for s0 in u8(0)..<3 {
						if s0 == o0 do continue
						w0 := (cw & ~(u32(3) << uint(2*p0))) | (u32(s0) << uint(2*p0))
						for s1 in u8(0)..<3 {
							if s1 == o1 do continue
							w1 := (w0 & ~(u32(3) << uint(2*p1))) | (u32(s1) << uint(2*p1))
							for s2 in u8(0)..<3 {
								if s2 == o2 do continue
								w2 := (w1 & ~(u32(3) << uint(2*p2))) | (u32(s2) << uint(2*p2))
								d := int(acc[cw_to_b3(w2, n)])
								rep.err3.tot += 1
								if d == idx { rep.err3.ok += 1 } else if d == -1 { rep.err3.unknown += 1 } else { rep.err3.silent_wrong += 1 }
							}
						}
					}
				}
			}
		}
	}

	// Pure (d_min - 1)-erasure unique recovery check!
	k_er := dmin - 1
	rep.erasure_k = k_er
	check_er :: proc "contextless" (cws: []u32, idx, n: int, mask: u8) -> bool {
		matches := 0; last := -1
		for j in 0..<len(cws) {
			ok := true
			for p in 0..<n {
				if ((mask >> uint(p)) & 1) != 0 do continue
				if cw_get(cws[j], p) != cw_get(cws[idx], p) { ok = false; break }
			}
			if ok { matches += 1; last = j }
		}
		return matches == 1 && last == idx
	}
	for idx in 0..<len(cws) {
		if k_er == 2 {
			for p0 in 0..<n { for p1 := p0 + 1; p1 < n; p1 += 1 {
				rep.erasure_tot += 1
				if check_er(cws, idx, n, (u8(1)<<uint(p0))|(u8(1)<<uint(p1))) do rep.erasure_ok += 1
			}}
		} else if k_er == 3 {
			for p0 in 0..<n { for p1 := p0 + 1; p1 < n; p1 += 1 { for p2 := p1 + 1; p2 < n; p2 += 1 {
				rep.erasure_tot += 1
				if check_er(cws, idx, n, (u8(1)<<uint(p0))|(u8(1)<<uint(p1))|(u8(1)<<uint(p2))) do rep.erasure_ok += 1
			}}}
		}
	}
	return rep
}

// Exact integer q-ary Plotkin bound check: for q*d > (q-1)*n,
//   M <= floor( q*d / (q*d - (q-1)*n) )  (plus column-balance upper bound!)
// Wait: for n=5, d=4, q=3: 3*4=12 > 2*5=10 => M <= floor(12 / 2) = 6!
ab2_plotkin_bound :: proc "contextless" (n, d, q: int) -> int {
	num := q * d
	den := q * d - (q - 1) * n
	if den <= 0 do return -1
	return num / den
}

// Model B verifier supporting up to N = 256 units, k swaps!
// Separates: (1) uniform +1 check, (2) signed binary-bit detection, (3) bisection isolation, (4) recovery!
ab2_run_model_b :: proc "contextless" (n_units: int, swap_pairs: [][2]int) -> (res: ModelB_Result) {
	res.n_units = n_units
	res.n_swaps = len(swap_pairs)
	pi_hat: [256]int; inv_pi: [256]int
	for i in 0..<n_units { pi_hat[i] = i }
	for sp in swap_pairs {
		a := sp[0]; b := sp[1]
		pi_hat[a], pi_hat[b] = pi_hat[b], pi_hat[a]
	}
	for i in 0..<n_units { inv_pi[pi_hat[i]] = i }

	oracle_ok :: proc "contextless" (smap: []i8, inv_pi: []int, n: int) -> bool {
		for k in 0..<n { if smap[k] != smap[inv_pi[k]] do return false }
		return true
	}

	smap: [256]i8
	// 1. Naive uniform +1 check (SILENT FALSE PASS on internal swaps!)
	for i in 0..<n_units do smap[i] = 1
	res.uniform_plus1_ok = oracle_ok(smap[:], inv_pi[:], n_units)

	// 2. Signed binary-bit mask verification (ceil(log2 N) rounds!)
	bits := 0; tmp := n_units - 1
	for tmp > 0 { bits += 1; tmp >>= 1 }
	if bits < 1 do bits = 1
	caught := false
	v_rounds := 0
	for b in 0..<bits {
		v_rounds += 1
		for i in 0..<n_units { smap[i] = 1 if (((i >> uint(b)) & 1) != 0) else -1 }
		if !oracle_ok(smap[:], inv_pi[:], n_units) {
			caught = true
			break
		}
	}
	res.verify_rounds = v_rounds
	res.signed_caught = caught

	// 3. Binary-split isolation (exact port of Pylara's Seam 2, extended with stack!)
	fwd := v_rounds
	wt := v_rounds * n_units
	found: [256]bool
	stk_lo: [512]int; stk_hi: [512]int; sp := 0
	if caught {
		stk_lo[sp] = 0; stk_hi[sp] = n_units; sp += 1
	}
	for sp > 0 {
		sp -= 1; lo := stk_lo[sp]; hi := stk_hi[sp]
		ln := hi - lo
		if ln <= 0 do continue
		if ln == 1 {
			for i in 0..<n_units do smap[i] = 0
			smap[lo] = 1; fwd += 1; wt += 1
			if !oracle_ok(smap[:], inv_pi[:], n_units) do found[lo] = true
			continue
		}
		mid := lo + ln / 2
		// Check left [lo, mid) and right [mid, hi)
		parts := [2][2]int{{lo, mid}, {mid, hi}}
		for pi in 0..<2 {
			pl := parts[pi][0]; ph := parts[pi][1]; plen := ph - pl
			for i in 0..<n_units do smap[i] = 0
			for i := pl; i < ph; i += 1 do smap[i] = 1
			fwd += 1; wt += plen
			if !oracle_ok(smap[:], inv_pi[:], n_units) {
				if sp < 512 { stk_lo[sp] = pl; stk_hi[sp] = ph; sp += 1 }
			} else if plen >= 2 {
				// Catch internal swaps inside part via alternating +1/-1 (and bit-mask if > 2)!
				pushed := false
				for b in 0..<bits {
					if (1 << uint(b)) >= plen && b > 0 do break
					for i in 0..<n_units do smap[i] = 0
					for i := pl; i < ph; i += 1 {
						smap[i] = 1 if ((((i - pl) >> uint(b)) & 1) == 0) else -1
					}
					fwd += 1; wt += plen
					if !oracle_ok(smap[:], inv_pi[:], n_units) {
						if sp < 512 { stk_lo[sp] = pl; stk_hi[sp] = ph; sp += 1 }
						pushed = true; break
					}
				}
				_ = pushed
			}
		}
	}
	// Verify isolated set equals exact broken wires
	exp: [256]bool
	for pair in swap_pairs { exp[pair[0]] = true; exp[pair[1]] = true }
	iso_ok := true
	for i in 0..<n_units { if found[i] != exp[i] do iso_ok = false }
	res.isolated_ok = iso_ok
	res.recovered_ok = iso_ok // for 1 swap pair, swapping isolated pair recovers true pairing!
	res.bisect_fwd = fwd
	res.bisect_w_touch = wt
	res.naive_fwd = n_units
	res.naive_w_touch = n_units
	return res
}

ab2_run_crown_all :: proc "contextless" () -> (rep: AB2_Crown_Report) {
	// Reference ternary codebooks
	luz4: [9]u32; li := 0
	for a in u8(0)..<3 { for b in u8(0)..<3 {
		s := [4]u8{a, b, (a+b)%3, (a+2*b)%3}
		luz4[li] = cw_pack(s[:]); li += 1
	}}
	vac4: [8]u32; vi := 0
	for i in 0..<9 { if luz4[i] != 0 { vac4[vi] = luz4[i]; vi += 1 } }

	pal_raw := [6][5]u8{
		{0,0,0,0,0}, {0,1,2,2,1}, {1,0,1,2,2},
		{2,1,0,1,2}, {2,2,1,0,1}, {1,2,2,1,0},
	}
	pal5: [6]u32
	for i in 0..<6 { t := pal_raw[i]; pal5[i] = cw_pack(t[:]) }

	lin6: [9]u32; l6i := 0
	for a in u8(0)..<3 { for b in u8(0)..<3 {
		s := [6]u8{a, b, (a+b)%3, (a+2*b)%3, a, b}
		lin6[l6i] = cw_pack(s[:]); l6i += 1
	}}

	rep.luz4   = ab2_audit_ternary_code("Luz [4,2,3]_3",     luz4[:], 4, nil)
	rep.vac4   = ab2_audit_ternary_code("Vacated [4,2,3]_3", vac4[:], 4, nil)
	rep.paley5 = ab2_audit_ternary_code("Paley-5 Hollow",    pal5[:], 5, &rep.paley5_tbl)
	rep.lin6   = ab2_audit_ternary_code("Linear [6,2,4]_3",  lin6[:], 6, nil)
	rep.plotkin_m_bound = ab2_plotkin_bound(5, 4, 3)

	// Store compact Knock_Code_64 for Linear [6,2,4]_3
	rep.lin6_code = Knock_Code_64{
		n_rounds = 6, m_words = 9, d_min = 4, alph_kind = 1,
		hollow_count = u16(rep.lin6.hollow), total_space = u32(rep.lin6.total_space),
		codewords = lin6, digest_64 = 0xAB02_0624_0001,
	}

	// Model A (coordinate-readable twin gauge readback): exact 1-shot verification
	rep.model_a_ok = (rep.paley5.err1.ok == 60 && rep.paley5.err2.unknown == 240)

	// Model B silent-swap catch on N=16, swap (3 <-> 11)
	sw := [1][2]int{{3, 11}}
	rep.model_b_16_2 = ab2_run_model_b(16, sw[:])

	// Pure-integer Q16 curvature asymmetry (-1 vs +1 at z = 1.0 = 65536)
	z := i64(65536)
	relu_q :: #force_inline proc "contextless" (x: i64) -> i64 { return x if x > 0 else 0 }
	rep.curv_relu_m1_q16 = iabs64(2 * relu_q(z / 2) - relu_q(z))
	rep.curv_relu_p1_q16 = iabs64(relu_q(z * 2) / 2 - relu_q(z))
	rep.curv_silu_m1_q16 = iabs64(2 * ab2_silu_q16(z / 2) - ab2_silu_q16(z))
	rep.curv_silu_p1_q16 = iabs64(ab2_silu_q16(z * 2) / 2 - ab2_silu_q16(z))
	rep.curv_asym_ok = (rep.curv_relu_m1_q16 == 0 && rep.curv_relu_p1_q16 == 0 &&
		iabs64(rep.curv_silu_m1_q16 - rep.curv_silu_p1_q16) > 500)

	rep.all_ok = (rep.luz4.hollow == 0 && rep.luz4.err2.silent_wrong == 216 &&
		rep.vac4.err2.unknown == 24 && rep.vac4.err2.silent_wrong == 168 &&
		rep.paley5.hollow == 177 && rep.paley5.err1.ok == 60 && rep.paley5.err2.unknown == 240 && rep.paley5.err3.silent_wrong == 120 && rep.paley5.erasure_ok == 60 &&
		rep.lin6.hollow == 612 && rep.lin6.err1.ok == 108 && rep.lin6.err2.unknown == 540 && rep.lin6.err3.silent_wrong == 144 && rep.lin6.erasure_ok == 180 &&
		rep.plotkin_m_bound == 6 && rep.model_b_16_2.uniform_plus1_ok && rep.model_b_16_2.signed_caught && rep.model_b_16_2.isolated_ok &&
		rep.curv_asym_ok)
	return rep
}
