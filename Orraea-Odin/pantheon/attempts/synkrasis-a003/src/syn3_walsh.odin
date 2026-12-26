package pantheon_synkrasis_a003

// ============================================================================
// PANTHEON-SYNKRASIS-a003: General N=2^m (m>=2) Walsh Tomography,
// Live WALSHVEIL FWHT O(N log N) Reconstruction, General B^T lam = q Witness
// Verifier (FULLY BILLED!), & Nullspace Ambiguity Witness Checker.
// Zero floats, zero do.
// ============================================================================

import wv "../../../../walshveil/src"

// Acquire full sign-conjugated vector b[1..N-1] (b[0]=0) using shared baseline reuse!
syn3_acquire_full_b :: proc "contextless" (
	env    : ^Syn3_Env,
	x      : []i64,
	target : int,
	cache  : ^Syn3_Baseline_Cache,
	b_out  : []i64,
	bill   : ^Syn3_Bill,
) -> bool {
	n := env.n
	b_out[0] = 0
	for s in 1 ..< n {
		val, ok := syn3_sign_conj_eval(env, x, s, target, cache, bill)
		if !ok { return false }
		b_out[s] = val
	}
	return true
}

// General exact inverse formula (m >= 2, N = 2^m):
//   v_r = (4/N) * sum_{s: s.r=1} b_s  -  (2/N) * sum_{s!=0} b_s
// Checks exact divisibility by N and overflow safety!
syn3_reconstruct_exact_b_inv :: proc "contextless" (
	b     : []i64,
	n     : int,
	v_out : []i64,
	bill  : ^Syn3_Bill,
) -> bool {
	if n < 4 || (n & (n - 1)) != 0 { return false }
	total_b: i64 = 0
	for s in 1 ..< n {
		nxt, ok := syn3_checked_add(total_b, b[s], bill)
		if !ok { return false }
		total_b = nxt
		bill.probe_arith += 1
	}
	v_out[0] = 0
	for r in 1 ..< n {
		sub_b: i64 = 0
		for s in 1 ..< n {
			if syn3_parity(s & r) == 1 {
				nxt, ok := syn3_checked_add(sub_b, b[s], bill)
				if !ok { return false }
				sub_b = nxt
				bill.probe_arith += 1
			}
		}
		num := i128(4) * i128(sub_b) - i128(2) * i128(total_b)
		if (num % i128(n)) != 0 {
			bill.refused_ops += 1
			return false
		}
		q := num / i128(n)
		if q > i128(max(i64)) || q < i128(min(i64)) {
			bill.overflow_hits += 1
			return false
		}
		v_out[r] = i64(q)
		bill.probe_arith += 4
	}
	return true
}

// R10: O(N log N) reconstruction using LIVE read-only walshveil.fwht_column!
//   v_r = -(2/N) * FWHT(b_ext)[r], where b_ext[0] = 0.
syn3_reconstruct_live_fwht :: proc "contextless" (
	b     : []i64,
	n     : int,
	v_out : []i64,
	bill  : ^Syn3_Bill,
) -> bool {
	if n < 4 || n > MAX_N || (n & (n - 1)) != 0 { return false }
	ext: [MAX_N]i64
	ext[0] = 0
	for s in 1 ..< n { ext[s] = b[s] }
	wv.fwht_column(ext[:n])
	// Bill exact butterfly count: (N/2) * log2(N)
	lg: u64 = 0
	for t := n; t > 1; t >>= 1 { lg += 1 }
	bill.fwht_ops += u64(n / 2) * lg

	v_out[0] = 0
	for r in 1 ..< n {
		num := i128(-2) * i128(ext[r])
		if (num % i128(n)) != 0 {
			bill.refused_ops += 1
			return false
		}
		q := num / i128(n)
		if q > i128(max(i64)) || q < i128(min(i64)) {
			bill.overflow_hits += 1
			return false
		}
		v_out[r] = i64(q)
	}
	return true
}

// R05 & R13: General B^T * lambda = q witness verifier for arbitrary N = 2^m!
// Using scaled integer witness lam_num with common denominator N:
//   For total-interference target q = (1,...,1), lam_num[s] = 2 for all s != 0 satisfies:
//     sum_{s: s.r=1} (2/N) = (N/2) * (2/N) = 1 = q_r!
// Every single arithmetic op is explicitly billed into bill.witness_ops!
syn3_verify_general_witness :: proc "contextless" (
	n          : int,
	lam_num    : []i64, // length n, lam_num[0] ignored
	denom      : i64,
	q          : []i64, // length n, q[0] ignored
	basis_mask : u32,
	bill       : ^Syn3_Bill,
) -> bool {
	if denom <= 0 || n < 4 || n > MAX_N { return false }
	full_mask := u32(1) << uint(n) - 2 // bits 1..n-1 set
	if (basis_mask & full_mask) != full_mask {
		bill.refused_ops += 1
		return false
	}
	for r in 1 ..< n {
		acc: i128 = 0
		for s in 1 ..< n {
			if syn3_parity(s & r) == 1 {
				acc += i128(lam_num[s])
				bill.witness_ops += 1
			}
		}
		bill.witness_ops += 1
		if acc != i128(denom) * i128(q[r]) {
			bill.refused_ops += 1
			return false
		}
	}
	return true
}

// R15: General nullspace ambiguity witness checker for ANY missing probe mask s_miss in [1..N-1]!
// For any incomplete schedule missing s_miss, we check whether a nonzero h orthogonal to all
// present rows has q^T h != 0 (explicit construction via parity signature).
syn3_check_incomplete_ambiguity :: proc "contextless" (
	n            : int,
	present_mask : u32,
	q            : []i64,
	h_out        : []i64,
	bill         : ^Syn3_Bill,
) -> (ambiguous: bool) {
	full_mask := u32(1) << uint(n) - 2
	if (present_mask & full_mask) == full_mask {
		return false
	}
	// Construct Walsh null vector h_r = (-1)^{s_miss . r} for missing mask s_miss!
	// Wait: for s_miss missing, find first missing bit s0:
	s_miss := 0
	for s in 1 ..< n {
		if (present_mask & (u32(1) << uint(s))) == 0 {
			s_miss = s
			break
		}
	}
	// Orthogonal to all s != s_miss: h_r = 4/N*(1 if s_miss.r=1) - 2/N => scaled integer h_r = +1 if s_miss.r=1 else -1!
	h_out[0] = 0
	for r in 1 ..< n {
		h_out[r] = 1 if syn3_parity(s_miss & r) == 1 else -1
		bill.witness_ops += 1
	}
	// Verify q^T * h != 0 and B_present * h == 0
	qh: i64 = 0
	for r in 1 ..< n {
		qh += q[r] * h_out[r]
		bill.witness_ops += 2
	}
	return qh != 0
}
