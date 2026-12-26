package pantheon_synkrasis_a002

// ============================================================================
// PANTHEON-SYNKRASIS-a002 (Pass A): Black-Box Integer Operator Environment
// Structural boundary: hidden matrix A & habitat are owned by Syn2_Env.
// Learners may call ONLY syn2_eval(env, x, bill) — zero truth peeking!
// Zero floats, zero do.
// ============================================================================

Syn2_Bill :: struct {
	op_calls    : u64,
	arith_ops   : u64,
	repair_ops  : u64,
	revokes     : u64,
}

Syn2_Rng :: struct { state : u64 }

syn2_rng_init :: #force_inline proc "contextless" (seed: u64) -> Syn2_Rng {
	return Syn2_Rng{state = seed ~ 0x9E37_79B9_7F4A_7C15}
}

syn2_rng_u64 :: #force_inline proc "contextless" (r: ^Syn2_Rng) -> u64 {
	r.state += 0x9E37_79B9_7F4A_7C15
	z := r.state
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

syn2_rng_range :: #force_inline proc "contextless" (r: ^Syn2_Rng, limit: u64) -> u64 {
	if limit <= 1 { return 0 }
	return syn2_rng_u64(r) % limit
}

syn2_mix64 :: #force_inline proc "contextless" (h, v: u64) -> u64 {
	return (h ~ v) * 0x0000_0100_0000_01B3
}

Syn2_Env :: struct {
	// Private operator coefficients (NEVER read by learners!)
	a_mat : [4][4]i64,
	epoch : u32,
}

syn2_env_init :: proc "contextless" (v1, v2, v3: i64, epoch: u32 = 1) -> Syn2_Env {
	e := Syn2_Env{epoch = epoch}
	e.a_mat[0][1] = v1
	e.a_mat[0][2] = v2
	e.a_mat[0][3] = v3
	return e
}

// Only authorized black-box evaluation boundary: y = A * x
syn2_eval :: proc "contextless" (env: ^Syn2_Env, x: [4]i64, bill: ^Syn2_Bill) -> [4]i64 {
	bill.op_calls += 1
	y: [4]i64
	for i in 0 ..< 4 {
		acc: i64 = 0
		for j in 0 ..< 4 {
			acc += env.a_mat[i][j] * x[j]
			bill.arith_ops += 2
		}
		y[i] = acc
	}
	return y
}
