package copy_wheel_ocellus

// ============================================================================
// Blade 1: Exact u128 F_p Berlekamp-Massey + False-Lock Bit-Budget Gate
// (p^k_confirm >= 2^B_bits) + Full Linear Complexity Profile.
// Zero floats, zero heap allocations.
// ============================================================================

@(private)
mul_mod_u64 :: #force_inline proc "contextless" (a, b, p: u64) -> u64 {
	return u64((u128(a) * u128(b)) % u128(p))
}

pow_mod_u64 :: proc "contextless" (base, exp, p: u64) -> u64 {
	if p <= 1 {
		return 0
	}
	res: u64 = 1
	b := base % p
	e := exp
	for e > 0 {
		if (e & 1) != 0 {
			res = mul_mod_u64(res, b, p)
		}
		b = mul_mod_u64(b, b, p)
		e >>= 1
	}
	return res
}

mod_norm_i128 :: proc "contextless" (x: i128, p: u64) -> u64 {
	pu := i128(p)
	r := x % pu
	if r < 0 {
		r += pu
	}
	return u64(r)
}

// Pure integer check: does p^k_confirm >= 2^b_bits hold (no floats/logs)?
bit_budget_met :: proc "contextless" (p: u64, k_confirm: int, b_bits: int) -> bool {
	if b_bits <= 0 {
		return true
	}
	if p <= 1 || k_confirm <= 0 || b_bits >= 127 {
		return false
	}
	target := u128(1) << uint(b_bits)
	acc: u128 = 1
	pu := u128(p)
	for _ in 0 ..< k_confirm {
		if acc >= target {
			return true
		}
		if acc > max(u128) / pu {
			return true
		}
		acc *= pu
	}
	return acc >= target
}

// Minimum k_confirm such that p^k_confirm >= 2^b_bits.
min_confirm_for_bit_budget :: proc "contextless" (p: u64, b_bits: int) -> int {
	if b_bits <= 0 {
		return 0
	}
	if p <= 1 {
		return 1 << 30
	}
	for k in 1 ..< 128 {
		if bit_budget_met(p, k, b_bits) {
			return k
		}
	}
	return 128
}

// Exact O(T^2) Berlekamp-Massey over prime field F_p.
// Returns C = [1, c_1, ..., c_L] satisfying seq[t] + sum_{k=1..L} c_k * seq[t-k] == 0 (mod p).
bm_fp_solve :: proc "contextless" (seq: []u64, p: u64, b_bits: int = 16, min_k_override: int = 0) -> Fp_Playbook {
	out := Fp_Playbook{prime = p, bit_budget = u8(b_bits), verdict = .Playbook_Acquiring}
	n := len(seq)
	if n == 0 || n > MAX_CW_LEN || p < 2 {
		out.verdict = .Stochastic_Or_High_Rank
		return out
	}
	out.seq_len = u8(n)

	c_arr: [MAX_CW_LEN + 1]u64
	b_arr: [MAX_CW_LEN + 1]u64
	t_arr: [MAX_CW_LEN + 1]u64
	c_arr[0] = 1
	b_arr[0] = 1
	L := 0
	m := 1
	b_val: u64 = 1

	for t in 0 ..< n {
		d := seq[t] % p
		for i := 1; i <= L; i += 1 {
			d = (d + mul_mod_u64(c_arr[i], seq[t - i] % p, p)) % p
		}
		if d == 0 {
			m += 1
		} else {
			for i := 0; i <= L; i += 1 {
				t_arr[i] = c_arr[i]
			}
			inv_b := pow_mod_u64(b_val, p - 2, p)
			coef := mul_mod_u64(d, inv_b, p)
			for i := 0; i <= n - m; i += 1 {
				if b_arr[i] != 0 {
					sub := mul_mod_u64(coef, b_arr[i], p)
					if c_arr[i + m] >= sub {
						c_arr[i + m] -= sub
					} else {
						c_arr[i + m] = c_arr[i + m] + p - sub
					}
				}
			}
			if 2 * L <= t {
				L_new := t + 1 - L
				for i := 0; i <= L; i += 1 {
					b_arr[i] = t_arr[i]
				}
				for i := L + 1; i <= n; i += 1 {
					b_arr[i] = 0
				}
				b_val = d
				L = L_new
				m = 1
			} else {
				m += 1
			}
		}
		out.profile[t] = u8(L)
	}

	out.degree = u8(L)
	for i := 0; i <= L; i += 1 {
		out.coeffs[i] = c_arr[i]
	}

	k_req := min_k_override if (min_k_override > 0) else min_confirm_for_bit_budget(p, b_bits)
	out.k_confirm = u8(min(k_req, 255))
	if 2 * L + k_req <= n && bit_budget_met(p, n - 2 * L, b_bits) {
		out.verdict = .Playbook_Locked_Fp
	} else if 2 * L + k_req <= n && min_k_override > 0 {
		// Explicit override path used strictly by Blowup #1 negative control.
		out.verdict = .Playbook_Locked_Fp
	} else {
		out.verdict = .Stochastic_Or_High_Rank
	}
	return out
}

bm_fp_predict :: proc "contextless" (prefix: []u64, pb: ^Fp_Playbook, dst: []u64) -> int {
	if pb == nil || pb.prime < 2 || len(prefix) < int(pb.degree) {
		return 0
	}
	buf: [MAX_CW_LEN * 2]u64
	p := pb.prime
	plen := min(len(prefix), MAX_CW_LEN)
	for i in 0 ..< plen {
		buf[i] = prefix[i] % p
	}
	L := int(pb.degree)
	steps := min(len(dst), MAX_CW_LEN)
	for s in 0 ..< steps {
		val: u64 = 0
		for k := 1; k <= L; k += 1 {
			term := mul_mod_u64(pb.coeffs[k], buf[plen + s - k], p)
			if val >= term {
				val -= term
			} else {
				val = val + p - term
			}
		}
		buf[plen + s] = val
		dst[s] = val
	}
	return steps
}
