package dmo

// ============================================================================
// DMO-00A · Developmental Memory Observatory (developmental-memory-observatory-v01)
// Shared Pure-Integer Types, Exact Rational Arithmetic, SplitMix64 PRNG,
// Partition Canonicalizer & Chained 64-byte Receipts.
//
// Zero floats, zero `do`, zero hardware `/` or `%` inside `src/*.odin`!
// Authority: proposed · Qualification: HOLD · Review: ai_only_self_audit
// ============================================================================

import "core:math/bits"

DMO_MAGIC      :: u32(0x444D_4F31) // "DMO1"
DMO_CHAIN_SEED :: u64(0xD00A_0001_2026_1225)
DMO_MAX_STATES :: 4096 // explicit resource cap for exhaustive enumeration

// Exact non-negative or signed rational num/den (den > 0) for oracle checks
Rat :: struct {
	num: i64,
	den: i64,
}

Dmo_Receipt_64 :: struct #align(64) {
	result_u64:  u64, // 0..8
	aux_u64:     u64, // 8..16
	metric_i64:  i64, // 16..24
	aux_i64:     i64, // 24..32
	epoch:       u64, // 32..40
	origin_root: u64, // 40..48
	magic:       u32, // 48..52
	count:       u32, // 52..56
	crucible:    u8,  // 56 (0..9 = M0..M9, 10 = discovery)
	status:      u8,  // 57 (0=PASS, 1=FAIL, 2=BOUNDED)
	flags:       u16, // 58..60
	_pad:        u32, // 60..64
}
#assert(size_of(Dmo_Receipt_64) == 64 && align_of(Dmo_Receipt_64) == 64)
#assert(offset_of(Dmo_Receipt_64, origin_root) == 40)

mix64 :: #force_inline proc "contextless" (v: u64) -> u64 {
	z := v
	z = (z ~ (z >> 30)) * 0xbf58476d1ce4e5b9
	z = (z ~ (z >> 27)) * 0x94d049bb133111eb
	return z ~ (z >> 31)
}

sm64 :: #force_inline proc "contextless" (st: ^u64) -> u64 {
	st^ += 0x9e3779b97f4a7c15
	return mix64(st^)
}

iabs64 :: #force_inline proc "contextless" (x: i64) -> i64 {
	return -x if x < 0 else x
}

RCP_LUT_Q16 := [16]u64{
	65536, 61681, 58254, 55188, 52429, 49932, 47662, 45590,
	43691, 41943, 40330, 38836, 37449, 36158, 34953, 33825,
}

// EXACT floor(an / d) with zero hardware `/` or `%`, overflow-safe for ALL u64!
exact_floor_div_u64 :: #force_inline proc "contextless" (an: u64, d: u64) -> u64 {
	if d == 0 { return 0 }
	if d == 1 { return an }
	if an < d { return 0 }
	if an < (u64(1) << 45) {
		lz := uint(bits.leading_zeros(d))
		e := 63 - lz
		u_q16 := (d << (16 - e)) if e <= 16 else (d >> (e - 16))
		idx := (u_q16 >> 12) & 15
		y := RCP_LUT_Q16[idx]
		for _ in 0 ..< 2 {
			uy := (u_q16 * y) >> 16
			y = (y * (131072 - uy)) >> 16
		}
		q := (an * y) >> (16 + e)
		for q > 0 && u128(q) * u128(d) > u128(an) { q -= 1 }
		for u128(q + 1) * u128(d) <= u128(an) { q += 1 }
		return q
	}
	// Exact binary long division for full 64-bit dividends (<= 64 iterations, zero overflow!)
	q: u64 = 0
	rem: u64 = 0
	for shift := 63; shift >= 0; shift -= 1 {
		rem = (rem << 1) | ((an >> uint(shift)) & 1)
		if rem >= d {
			rem -= d
			q |= u64(1) << uint(shift)
		}
	}
	return q
}

exact_rem_u64 :: #force_inline proc "contextless" (an: u64, d: u64) -> u64 {
	q := exact_floor_div_u64(an, d)
	return an - q * d
}

// Exact integer gcd (Stein's binary GCD — zero `/` or `%`!)
gcd_u64 :: proc "contextless" (a_in, b_in: u64) -> u64 {
	a := a_in; b := b_in
	if a == 0 { return b }
	if b == 0 { return a }
	shift := bits.trailing_zeros(a | b)
	a >>= bits.trailing_zeros(a)
	for b != 0 {
		b >>= bits.trailing_zeros(b)
		if a > b { a, b = b, a }
		b -= a
	}
	return a << shift
}

// Exact integer scaled division: round_half_away(num * scale / den)
exact_scaled_round_i64 :: #force_inline proc "contextless" (num: i64, scale: u64, den: u64) -> i64 {
	if den == 0 { return 0 }
	neg := num < 0
	an := u64(-num if neg else num)
	// Multiply carefully using u128 to prevent overflow!
	prod := u128(an) * u128(scale)
	d128 := u128(den)
	// Fall back to exact shift-subtract long division for >64-bit intermediates
	if prod <= u128(max(u64)) {
		p64 := u64(prod)
		q := exact_floor_div_u64(p64, den)
		rem := p64 - q * den
		if (rem << 1) >= den { q += 1 }
		return -i64(q) if neg else i64(q)
	}
	q128: u128 = 0
	r128: u128 = 0
	for bit := 127; bit >= 0; bit -= 1 {
		r128 = (r128 << 1) | ((prod >> uint(bit)) & 1)
		if r128 >= d128 {
			r128 -= d128
			q128 |= u128(1) << uint(bit)
		}
	}
	if (r128 << 1) >= d128 { q128 += 1 }
	res := i64(q128)
	return -res if neg else res
}

// Exact integer floor sqrt (zero floats!)
isqrt_u64 :: proc "contextless" (n: u64) -> u64 {
	if n < 2 { return n }
	x := n
	y := (x + 1) >> 1
	for y < x {
		x = y
		y = (x + exact_floor_div_u64(n, x)) >> 1
	}
	return x
}

// Receipt chain
Ledger :: struct {
	root:  u64,
	epoch: u64,
}

seal_receipt :: proc "contextless" (l: ^Ledger, r: ^Dmo_Receipt_64) {
	l.epoch += 1
	r.epoch = l.epoch
	r.magic = DMO_MAGIC
	words := transmute([8]u64)r^
	h := l.root
	for w, i in words {
		if i == 5 { continue }
		h = mix64(h ~ w)
	}
	r.origin_root = h
	l.root = h
}

// Finite State Machine (explicit transitions & outputs for M0, M1, M2, M4, M8, Discovery)
Fsm :: struct {
	n_states:  int,
	n_inputs:  int,
	init_s:    int,
	trans:     []int, // size n_states * n_inputs
	out_val:   []int, // size n_states (snapshot output)
	bounded:   bool,
}

fsm_make :: proc(n_states, n_inputs, init_s: int) -> Fsm {
	return Fsm{
		n_states = n_states,
		n_inputs = n_inputs,
		init_s   = init_s,
		trans    = make([]int, n_states * n_inputs),
		out_val  = make([]int, n_states),
	}
}

fsm_destroy :: proc(f: ^Fsm) {
	delete(f.trans)
	delete(f.out_val)
	f^ = {}
}

fsm_step :: #force_inline proc "contextless" (f: ^Fsm, s, u: int) -> int {
	return f.trans[s * f.n_inputs + u]
}

// Count exact reachable states from f.init_s via BFS
fsm_reachable_mask :: proc(f: ^Fsm) -> (reach: []bool, count: int) {
	reach = make([]bool, f.n_states)
	queue := make([]int, f.n_states)
	defer delete(queue)
	head := 0; tail := 0
	if f.init_s >= 0 && f.init_s < f.n_states {
		reach[f.init_s] = true
		queue[tail] = f.init_s; tail += 1
		count = 1
	}
	for head < tail {
		s := queue[head]; head += 1
		for u in 0 ..< f.n_inputs {
			ns := fsm_step(f, s, u)
			if ns >= 0 && ns < f.n_states && !reach[ns] {
				reach[ns] = true
				queue[tail] = ns; tail += 1
				count += 1
			}
		}
	}
	return reach, count
}

// Canonicalize an integer label slice into contiguous 0..n_classes-1 (over mask if non-nil!)
canonicalize_partition :: proc(sigs: []u64, mask: []bool = nil) -> (cls: []int, n_classes: int) {
	n := len(sigs)
	cls = make([]int, n)
	rep_sig := make([]u64, n)
	defer delete(rep_sig)
	for i in 0 ..< n {
		if mask != nil && !mask[i] { cls[i] = -1; continue }
		found := -1
		for c in 0 ..< n_classes {
			if rep_sig[c] == sigs[i] { found = c; break }
		}
		if found < 0 {
			found = n_classes
			rep_sig[n_classes] = sigs[i]
			n_classes += 1
		}
		cls[i] = found
	}
	return cls, n_classes
}

// Hash a vector of integer signatures into a deterministic 64-bit key,
// with collision-safe exact comparison helper in partitions.odin!
hash_u64_slice :: #force_inline proc "contextless" (vals: []int) -> u64 {
	h: u64 = 0xCBF2_9CE4_8422_2325
	for v in vals {
		h = mix64(h ~ u64(v + 0x1000))
	}
	return h
}
