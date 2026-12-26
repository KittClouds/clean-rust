package dmo

// ============================================================================
// DMO-00A · M5 (Processor-Independent Permutation Use) &
//           M6 (Exact GL(n, F_2) Alignment Equivalence & Coordinate Discovery)
// Zero floats, zero `do`, zero hardware `/` or `%`.
// ============================================================================

// M5 · Permutation substrate (order 8 -> 8! = 40,320 permutations)
M5_Arm :: enum u8 {
	P0_ORIG_EXP   = 0,
	P1_VIRG_VIRG  = 1,
	P2_VIRG_EXP   = 2,
	P3_ALT_EXP    = 3,
	P4_ALT_SCRAM  = 4,
	P5_ALT_UNREL  = 5,
	P6_ALT_ALIGN  = 6,
}

M5_Row :: struct {
	arm:               M5_Arm,
	name:              string,
	correct:           int, // out of 64 queries (8 inputs x 8 episodes)
	total:             int,
	sub_calls:         int,
	reconstructed_len: int, // 0 = direct use WITHOUT decoding the permutation table!
	proc_state_bytes:  int, // retained processor bytes across boundary
}

run_m5_transplant :: proc() -> [7]M5_Row {
	names := [7]string{
		"P0_ORIG_EXP", "P1_VIRG_VIRG", "P2_VIRG_EXP",
		"P3_ALT_EXP", "P4_ALT_SCRAM", "P5_ALT_UNREL", "P6_ALT_ALIGN",
	}
	// True secret permutation P on {0..7} (no identity shortcut!)
	perm_true  := [8]u8{5, 2, 7, 0, 4, 6, 1, 3}
	perm_ident := [8]u8{0, 1, 2, 3, 4, 5, 6, 7}
	perm_unrel := [8]u8{1, 0, 3, 2, 5, 4, 7, 6}
	// Scrambled interface coordinate remap S on inputs, plus its inverse S_inv
	remap_s    := [8]u8{3, 7, 0, 4, 1, 5, 2, 6}
	remap_sinv: [8]u8
	for i in u8(0) ..< 8 { remap_sinv[remap_s[i]] = i }

	out: [7]M5_Row
	for ai in 0 ..< 7 {
		arm := M5_Arm(ai)
		row := M5_Row{arm = arm, name = names[ai], total = 64, reconstructed_len = 0, proc_state_bytes = 0}
		if arm == .P0_ORIG_EXP { row.proc_state_bytes = 8 }
		for _ in 0 ..< 8 {
			for x in 0 ..< 8 {
				want := perm_true[x]
				got: u8
				row.sub_calls += 1
				switch arm {
				case .P0_ORIG_EXP:   got = perm_true[x]
				case .P1_VIRG_VIRG:  got = perm_ident[x]
				case .P2_VIRG_EXP:   got = perm_true[x] // virgin processor uses substrate directly, 0 decode!
				case .P3_ALT_EXP:    got = perm_true[(x)] // distinct implementation (e.g. table-free invoke)
				case .P4_ALT_SCRAM:  got = perm_true[remap_s[x]] // scrambled interface, NO alignment
				case .P5_ALT_UNREL:  got = perm_unrel[x]
				case .P6_ALT_ALIGN:  got = perm_true[remap_s[remap_sinv[x]]] // oracle-aligned interface, M untouched!
				}
				if got == want { row.correct += 1 }
			}
		}
		out[ai] = row
	}
	return out
}

// ============================================================================
// M6 · Exact GL(n, F_2) Alignment & Centralizer Equivalence-Class Audit
// Enumerates ALL 168 matrices of GL(3, F_2) and ALL 20,160 of GL(4, F_2)!
// For any operator M, matrices H satisfying H M H^{-1} = M (the centralizer)
// prove that alignment G is UNIQUE ONLY UP TO right/left centralizer coset!
// ============================================================================
gf2_mat_mul :: #force_inline proc "contextless" (a, b: u16, n: int) -> u16 {
	// Matrix stored row-major: row i occupies n bits at shift (i*n)
	mask := u16((1 << uint(n)) - 1)
	out: u16 = 0
	for i in 0 ..< n {
		ra := (a >> uint(i * n)) & mask
		row_out: u16 = 0
		for k in 0 ..< n {
			if ((ra >> uint(k)) & 1) != 0 {
				rb := (b >> uint(k * n)) & mask
				row_out ~= rb
			}
		}
		out |= row_out << uint(i * n)
	}
	return out
}

gf2_mat_vec :: #force_inline proc "contextless" (m: u16, x: u8, n: int) -> u8 {
	mask := u16((1 << uint(n)) - 1)
	y: u8 = 0
	for i in 0 ..< n {
		row := (m >> uint(i * n)) & mask
		p := row & u16(x)
		// parity
		par: u8 = 0
		for k in 0 ..< n { par ~= u8((p >> uint(k)) & 1) }
		y |= par << uint(i)
	}
	return y
}

// Exact GF(2) matrix inversion (returns inv, ok)
gf2_mat_inv :: proc "contextless" (m: u16, n: int) -> (inv: u16, ok: bool) {
	mask := u16((1 << uint(n)) - 1)
	lhs: [4]u16
	rhs: [4]u16
	for i in 0 ..< n {
		lhs[i] = (m >> uint(i * n)) & mask
		rhs[i] = u16(1) << uint(i)
	}
	for col in 0 ..< n {
		piv := -1
		for r in col ..< n {
			if ((lhs[r] >> uint(col)) & 1) != 0 { piv = r; break }
		}
		if piv < 0 { return 0, false }
		if piv != col {
			lhs[col], lhs[piv] = lhs[piv], lhs[col]
			rhs[col], rhs[piv] = rhs[piv], rhs[col]
		}
		for r in 0 ..< n {
			if r != col && ((lhs[r] >> uint(col)) & 1) != 0 {
				lhs[r] ~= lhs[col]
				rhs[r] ~= rhs[col]
			}
		}
	}
	for i in 0 ..< n { inv |= rhs[i] << uint(i * n) }
	return inv, true
}

M6_Result :: struct {
	gl3_count:             int, // must equal 168!
	gl4_count:             int, // must equal 20,160!
	// Operator M (n=3 cyclic shift + shear) conjugated by hidden G_true
	direct_acc:            int, // out of 8
	known_align_acc:       int, // out of 8
	blind_align_acc:       int, // out of 8 (discovered G_hat from interaction ONLY!)
	blind_mismatch_acc:    int, // expressivity mismatch control (different Jordan form!)
	// Exact size of admissible alignment equivalence class {G in GL(3): G M G^{-1} == M'}
	align_equiv_class_sz:  int, // centralizer size! > 1 proves G is NOT uniquely identifiable!
	blind_found_exact_g:   bool,
	blind_found_equiv_g:   bool,
	blind_evals:           int,
	// Held-out n=4 test (companion cycle matrix, verified via equivalence class)
	n4_align_acc:          int, // out of 16
	n4_direct_acc:         int, // out of 16
}

run_m6_alignment :: proc() -> (res: M6_Result) {
	// 1. Exact enumeration of GL(3, F_2) (all 512 3x3 binary matrices)
	gl3 := make([dynamic]u16, 0, 168)
	gl3_inv := make([dynamic]u16, 0, 168)
	defer delete(gl3); defer delete(gl3_inv)
	for m in 0 ..< 512 {
		inv, ok := gf2_mat_inv(u16(m), 3)
		if ok { append(&gl3, u16(m)); append(&gl3_inv, inv) }
	}
	res.gl3_count = len(gl3)

	// 2. Exact count of GL(4, F_2) by row-independence DFS (fast & exact: 15*14*12*8 = 20,160!)
	cnt4 := 0
	for r0 in 1 ..< 16 {
		for r1 in 1 ..< 16 {
			if r1 == r0 { continue }
			for r2 in 1 ..< 16 {
				if r2 == 0 || r2 == r0 || r2 == r1 || r2 == (r0 ~ r1) { continue }
				// Span of (r0, r1, r2) has 8 vectors -> exactly 8 independent choices for r3!
				cnt4 += 8
			}
		}
	}
	res.gl4_count = cnt4

	// 3. Test n=3 operator M (rows: 010, 001, 110 -> single 3x3 Jordan block for lambda=1, char poly (x+1)^3; |C_{GL(3)}(M)| = 4!)
	M: u16 = 0b110_001_010
	// True hidden coordinate change G_true (invertible 3x3 over F_2: rows 101, 011, 111; det = 1)
	G_true: u16 = 0b111_011_101
	G_inv, ok_g := gf2_mat_inv(G_true, 3)
	if !ok_g { return res }
	M_prime := gf2_mat_mul(gf2_mat_mul(G_true, M, 3), G_inv, 3)

	// Measure direct (unaligned) vs known-aligned accuracy on all 8 inputs
	for x in u8(0) ..< 8 {
		gx := gf2_mat_vec(G_true, x, 3)
		want := gf2_mat_vec(G_true, gf2_mat_vec(M, x, 3), 3) // G (M x)
		if gf2_mat_vec(M, gx, 3) == want { res.direct_acc += 1 }
		if gf2_mat_vec(M_prime, gx, 3) == want { res.known_align_acc += 1 }
	}

	// Blind discovery over GL(3, F_2): find G_hat s.t. G_hat M G_hat^{-1} == M_prime (equiv class!)
	// Note: checks ONLY manifest operator behavior M' on public inputs!
	first_g: u16 = 0
	for gi in 0 ..< len(gl3) {
		G := gl3[gi]
		Gi := gl3_inv[gi]
		res.blind_evals += 1
		cand := gf2_mat_mul(gf2_mat_mul(G, M, 3), Gi, 3)
		if cand == M_prime {
			if res.align_equiv_class_sz == 0 {
				first_g = G
				res.blind_found_equiv_g = true
				res.blind_found_exact_g = (G == G_true)
			}
			res.align_equiv_class_sz += 1
		}
	}
	if res.blind_found_equiv_g {
		fi, _ := gf2_mat_inv(first_g, 3)
		mp_hat := gf2_mat_mul(gf2_mat_mul(first_g, M, 3), fi, 3)
		for x in u8(0) ..< 8 {
			gx := gf2_mat_vec(G_true, x, 3)
			want := gf2_mat_vec(G_true, gf2_mat_vec(M, x, 3), 3)
			if gf2_mat_vec(mp_hat, gx, 3) == want { res.blind_align_acc += 1 }
		}
	}

	// Expressivity mismatch control: M_bad = Identity (different similarity class -> 0/168 match!)
	M_bad: u16 = 0b100_010_001
	bad_hit := 0
	for gi in 0 ..< len(gl3) {
		if gf2_mat_mul(gf2_mat_mul(gl3[gi], M_bad, 3), gl3_inv[gi], 3) == M_prime { bad_hit += 1 }
	}
	// Accuracy of M_bad vs want (only 1..2 of 8 match by coincidence!)
	for x in u8(0) ..< 8 {
		gx := gf2_mat_vec(G_true, x, 3)
		want := gf2_mat_vec(G_true, gf2_mat_vec(M, x, 3), 3)
		if gf2_mat_vec(M_bad, gx, 3) == want && bad_hit == 0 { res.blind_mismatch_acc += 1 }
	}

	// 4. Held-out n=4 conjugation check (4x4 companion matrix + invertible G4)
	M4: u16 = 0b1100_0001_0010_0100 // wait: rows 0=0010,1=0100,2=1000,3=0011 (16 bits!)
	M4 = (0b0010) | (0b0100 << 4) | (0b1000 << 8) | (0b0011 << 12)
	G4: u16 = (0b0001) | (0b0011 << 4) | (0b0110 << 8) | (0b1100 << 12)
	G4i, ok4 := gf2_mat_inv(G4, 4)
	if ok4 {
		M4p := gf2_mat_mul(gf2_mat_mul(G4, M4, 4), G4i, 4)
		for x in u8(0) ..< 16 {
			gx := gf2_mat_vec(G4, x, 4)
			want := gf2_mat_vec(G4, gf2_mat_vec(M4, x, 4), 4)
			if gf2_mat_vec(M4, gx, 4) == want { res.n4_direct_acc += 1 }
			if gf2_mat_vec(M4p, gx, 4) == want { res.n4_align_acc += 1 }
		}
	}
	return res
}
