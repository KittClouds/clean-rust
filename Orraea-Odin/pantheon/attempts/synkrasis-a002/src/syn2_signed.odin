package pantheon_synkrasis_a002

// ============================================================================
// PANTHEON-SYNKRASIS-a002 (Pass B & C): Exact Sign-Conjugated Probes,
// Corrected XOR Plane (Bv=(0,0,2a) -> 14 for a=7), & Signed Witness Verifier.
// Zero floats, zero do. Imports live walshveil read-only!
// ============================================================================

import wv "../../../../walshveil/src"

// Exact relative-identity sign-conjugated probe via live black-box syn2_eval.
// For target row 0 and mask s in {1, 2, 3}: b_s = sum_{r in {1,2,3}: (s & r) odd} v_r.
syn2_sign_probe :: proc "contextless" (env: ^Syn2_Env, mask: int, bill: ^Syn2_Bill) -> i64 {
	total: i64 = 0
	for r in 1 ..< 4 {
		par := 0
		if (mask & r) != 0 {
			m := mask & r
			for m != 0 {
				par ~= m & 1
				m >>= 1
			}
		}
		if par == 1 {
			x: [4]i64
			x[r] = 1
			y := syn2_eval(env, x, bill)
			total += y[0]
			bill.arith_ops += 1
		}
	}
	return total
}

// Verify exact integer dyadic witness 2 * (B^T * lam_num) == 2 * q  (i.e. B^T * (lam_num / 2) == q)
// Full B = [[1,0,1],[0,1,1],[1,1,0]], target q = [1,1,1], valid lam_num = [1,1,1].
syn2_verify_witness :: proc "contextless" (lam_num: [3]i64, q: [3]i64, basis_mask: u32) -> bool {
	if (basis_mask & 0x7) != 0x7 {
		// Incomplete schedule admits nullspace ambiguity -> refuse!
		return false
	}
	B := [3][3]i64{
		{1, 0, 1},
		{0, 1, 1},
		{1, 1, 0},
	}
	for c in 0 ..< 3 {
		acc: i64 = 0
		for r in 0 ..< 3 {
			acc += B[r][c] * lam_num[r]
		}
		if acc != 2 * q[c] {
			return false
		}
	}
	return true
}

// Exact nullspace ambiguity check for incomplete schedule B_inc (basis_mask == 0x3, missing XOR plane)
// Returns true iff nonzero h exists with B_inc * h == 0 and q^T * h != 0.
syn2_incomplete_has_nullspace_ambiguity :: proc "contextless" (q: [3]i64) -> (ambig: bool, h: [3]i64) {
	h = [3]i64{1, 1, -1}
	// B_inc * h = [1*1 + 0*1 + 1*(-1), 0*1 + 1*1 + 1*(-1)] == [0, 0]
	qh := q[0] * h[0] + q[1] * h[1] + q[2] * h[2]
	return qh != 0, h
}

// Exact dyadic inverse reconstruction from b = (b0, b1, bx)
syn2_reconstruct_v :: proc "contextless" (b: [3]i64, bill: ^Syn2_Bill) -> (v: [3]i64, exact: bool) {
	n0 := b[0] - b[1] + b[2]
	n1 := -b[0] + b[1] + b[2]
	n2 := b[0] + b[1] - b[2]
	bill.arith_ops += 6
	if (n0 & 1) != 0 || (n1 & 1) != 0 || (n2 & 1) != 0 {
		return v, false
	}
	return [3]i64{n0 >> 1, n1 >> 1, n2 >> 1}, true
}

// Live WALSHVEIL FWHT involution verification
syn2_check_live_walshveil :: proc "contextless" (a: i64) -> bool {
	buf := [8]i64{a, a, -a, 0, 5, -3, 2, -1}
	orig := buf
	wv.fwht_column(buf[:])
	wv.fwht_column(buf[:])
	for i in 0 ..< 8 {
		if buf[i] != orig[i] * 8 { return false }
	}
	return true
}
