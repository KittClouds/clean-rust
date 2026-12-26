package pantheon_synkrasis_a003

// ============================================================================
// PANTHEON-SYNKRASIS-a003: Opaque Instrument, Checked Integer Arithmetic,
// Distinct Generations (op/obs/topo/cert), & Actual D_z F(D_z x) Sign Probes.
// Zero floats, zero do.
// ============================================================================

MAX_N :: 32

Syn3_Bill :: struct {
	op_calls       : u64,
	cache_hits     : u64,
	op_arith       : u64,
	sign_flips     : u64,
	probe_arith    : u64,
	fwht_ops       : u64,
	witness_ops    : u64,
	color_checks   : u64,
	color_repairs  : u64,
	edge_adds      : u64,
	edge_retires   : u64,
	kodi_evals     : u64,
	echo_probes    : u64,
	refused_ops    : u64,
	overflow_hits  : u64,
}

Syn3_Rng :: struct { state : u64 }

syn3_rng_init :: #force_inline proc "contextless" (seed: u64) -> Syn3_Rng {
	return Syn3_Rng{state = seed ~ 0x9E37_79B9_7F4A_7C15}
}

syn3_rng_u64 :: #force_inline proc "contextless" (r: ^Syn3_Rng) -> u64 {
	r.state += 0x9E37_79B9_7F4A_7C15
	z := r.state
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

syn3_rng_range :: #force_inline proc "contextless" (r: ^Syn3_Rng, limit: u64) -> u64 {
	if limit <= 1 { return 0 }
	return syn3_rng_u64(r) % limit
}

syn3_mix64 :: #force_inline proc "contextless" (h, v: u64) -> u64 {
	return (h ~ v) * 0x0000_0100_0000_01B3
}

// R14: Checked signed i64 arithmetic (explicit overflow refusal!)
syn3_checked_add :: #force_inline proc "contextless" (a, b: i64, bill: ^Syn3_Bill) -> (res: i64, ok: bool) {
	if b > 0 && a > max(i64) - b { bill.overflow_hits += 1; return 0, false }
	if b < 0 && a < min(i64) - b { bill.overflow_hits += 1; return 0, false }
	return a + b, true
}

syn3_checked_sub :: #force_inline proc "contextless" (a, b: i64, bill: ^Syn3_Bill) -> (res: i64, ok: bool) {
	if b < 0 && a > max(i64) + b { bill.overflow_hits += 1; return 0, false }
	if b > 0 && a < min(i64) + b { bill.overflow_hits += 1; return 0, false }
	return a - b, true
}

syn3_checked_mul :: #force_inline proc "contextless" (a, b: i64, bill: ^Syn3_Bill) -> (res: i64, ok: bool) {
	p := i128(a) * i128(b)
	if p > i128(max(i64)) || p < i128(min(i64)) {
		bill.overflow_hits += 1
		return 0, false
	}
	return i64(p), true
}

// R11: Opaque environment holding hidden operator matrix A privately
Syn3_Env :: struct {
	n      : int,
	a_mat  : [MAX_N][MAX_N]i64,
	op_gen : u32,
}

// R02: Valid shared-baseline cache keyed strictly on (op_gen, x)
Syn3_Baseline_Cache :: struct {
	valid  : bool,
	op_gen : u32,
	x      : [MAX_N]i64,
	y      : [MAX_N]i64,
}

syn3_parity :: #force_inline proc "contextless" (v: int) -> int {
	p := 0
	m := v
	for m != 0 {
		p ~= m & 1
		m >>= 1
	}
	return p
}

// Only authorized black-box evaluation boundary: y = A * x (checked i64!)
syn3_eval :: proc "contextless" (env: ^Syn3_Env, x: []i64, y_out: []i64, bill: ^Syn3_Bill) -> bool {
	n := env.n
	bill.op_calls += 1
	for i in 0 ..< n {
		acc: i64 = 0
		for j in 0 ..< n {
			prod, mok := syn3_checked_mul(env.a_mat[i][j], x[j], bill)
			if !mok { return false }
			nxt, aok := syn3_checked_add(acc, prod, bill)
			if !aok { return false }
			acc = nxt
			bill.op_arith += 2
		}
		y_out[i] = acc
	}
	return true
}

// R01 & R02: ACTUAL sign-conjugated evaluation b_s(x) = (F(x) - D_s F(D_s x)) / 2
// Executes F on the COMPLETE vector x (reusing valid shared baseline!) and D_s x!
syn3_sign_conj_eval :: proc "contextless" (
	env    : ^Syn3_Env,
	x      : []i64,
	mask_s : int,
	target : int,
	cache  : ^Syn3_Baseline_Cache,
	bill   : ^Syn3_Bill,
) -> (b_val: i64, ok: bool) {
	n := env.n
	y_base: [MAX_N]i64
	same_x := cache.valid && cache.op_gen == env.op_gen
	if same_x {
		for i in 0 ..< n {
			if cache.x[i] != x[i] { same_x = false; break }
		}
	}
	if same_x {
		for i in 0 ..< n { y_base[i] = cache.y[i] }
		bill.cache_hits += 1
	} else {
		if !syn3_eval(env, x, y_base[:n], bill) { return 0, false }
		cache.valid = true
		cache.op_gen = env.op_gen
		for i in 0 ..< n {
			cache.x[i] = x[i]
			cache.y[i] = y_base[i]
		}
	}
	// Construct complete sign-modulated input D_s x (diagonal sign d_j = (-1)^{s . j})
	dx: [MAX_N]i64
	for j in 0 ..< n {
		if syn3_parity(mask_s & j) == 1 {
			dx[j] = -x[j]
			bill.sign_flips += 1
		} else {
			dx[j] = x[j]
		}
	}
	y_mod: [MAX_N]i64
	if !syn3_eval(env, dx[:n], y_mod[:n], bill) { return 0, false }
	// Unconjugate target component: (D_s y_mod)_target
	d_t := i64(-1) if syn3_parity(mask_s & target) == 1 else i64(1)
	conj_t, mok := syn3_checked_mul(d_t, y_mod[target], bill)
	if !mok { return 0, false }
	diff, sok := syn3_checked_sub(y_base[target], conj_t, bill)
	if !sok { return 0, false }
	bill.probe_arith += 2
	if (diff & 1) != 0 {
		// Exact parity failure => incompatible / non-linear / corrupted!
		bill.refused_ops += 1
		return 0, false
	}
	return diff >> 1, true
}
