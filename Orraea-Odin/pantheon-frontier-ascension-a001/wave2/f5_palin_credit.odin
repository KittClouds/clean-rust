package pfa_wave2

import pfa "../shared"

// ============================================================================
// F5 · PALIN-CREDIT (Palindromia x Plasticity · Reversible Temporal Credit)
//   Exact 16x16 Margolus reversible cellular automaton (`F5_Planes :: [4]u64`,
//   32 B state) supporting:
//     - `FEISTEL2X2`: invertible nonlinear 4-round law (frozen rollout)
//     - `FEISTEL2X2_KEYED`: SplitMix64 round-keyed 4-round law + reversible
//       input stream (PRNG key OR explicitly charged input log) + reversible
//       online plastic mask-weight update (invertible rotate-XOR + Weyl undo)
//     - `IRREV_CLIP_OR`: explicit irreversible bit-OR saturation counterexample
//   Compares 7 temporal-credit architectures (M0..M6) across horizons
//   T in {16, 64, 256, 1024, 4096} over 32 dev + 128 sealed confirm seeds.
//   Strict Covenant: Zero floats, zero `do`, zero hardware `/` or `%`.
// ============================================================================

F5_DEV_SEEDS    :: 32
F5_CONF_SEEDS   :: 128
F5_TOT_SEEDS    :: F5_DEV_SEEDS + F5_CONF_SEEDS
F5_NUM_HORIZONS :: 5
F5_NUM_ARCHS    :: 7
F5_MAX_T        :: 4096
F5_MAX_CKPTS    :: 65
F5_TRUNC_WIN    :: 8
F5_QUERY_K      :: 16

F5_WEYL_GAMMA   :: u64(0x9E37_79B9_7F4A_7C15)
F5_SEED_BASE    :: u64(0xF500_2026_0001)
F5_OP_STEP      :: u64(52)
F5_OP_FROZEN    :: u64(32)
F5_OP_SNAP_COPY :: u64(9)
F5_OP_READOUT   :: u64(16)
F5_OP_ELIG_TICK :: u64(32)

@(rodata)
F5_HORIZONS := [F5_NUM_HORIZONS]u32{16, 64, 256, 1024, 4096}

F5_Planes :: [4]u64 // 32 B: 16x16 Margolus bitplanes (TL, TR, BL, BR)

F5_Law_Kind :: enum u8 {
	FEISTEL2X2       = 0, // frozen invertible nonlinear 4-round law
	FEISTEL2X2_KEYED = 1, // keyed 4-round law + online reversible plasticity
	IRREV_CLIP_OR    = 2, // irreversible bit-OR saturation counterexample
}

F5_Input_Mode :: enum u8 {
	INPUT_PRNG_KEYED  = 0, // deterministic reversible Weyl + SplitMix64 input stream
	INPUT_CHARGED_LOG = 1, // explicitly charged 8B-per-tick external input log
}

F5_Arch_Id :: enum u8 {
	M0_FULL_TAPE             = 0,
	M1_CHECKPOINT_RECOMP     = 1,
	M2_INVERSE_RECON         = 2,
	M3_COUNTERFACTUAL_CREDIT = 3,
	M4_TRUNCATED_TRACE       = 4,
	M5_FWD_ELIGIBILITY       = 5,
	M6_IRREV_OVERWRITE_NEG   = 6,
}

F5_Snapshot :: struct {
	s:   F5_Planes, // 32 B active 16x16 lattice bitplanes
	w:   F5_Planes, // 32 B plastic mask-weight bitplanes
	rng: u64,       //  8 B reversible Weyl clock-PRNG state
}
#assert(size_of(F5_Snapshot) == 72)

F5_Cell_Row :: struct {
	horizon:              u32,
	arch:                 F5_Arch_Id,
	law:                  F5_Law_Kind,
	n_dev:                u32,
	n_conf:               u32,
	peak_bytes:           u64,
	m0_ref_bytes:         u64,
	byte_ratio_x100:      u64, // (m0_ref_bytes * 100) / peak_bytes via shift-sub div
	fwd_ops:              u64,
	rev_ops:              u64,
	recomp_ops:           u64,
	credit_ops:           u64,
	total_ops:            u64,
	mean_total_ops:       u64,
	exact_state_pm:       u32, // 1000 = 1000 out of 1000 bit-exact states across T x 128 conf
	dev_exact_state_pm:   u32,
	mean_bit_err_q8:      i64, // 0 when bit-exact
	credit_queries:       u64,
	credit_mismatches:    u64, // 0 vs M0_FULL_TAPE
	dev_credit_mismatches:u64,
	credit_mae_q8:        i64,
	early_credit_hits:    u64, // non-zero early causal credits (t < T - 8) matched
	credit_evaluated:     bool,
}

F5_Mode_Audit :: struct {
	feistel_block_bijective_cnt:  u32, // 16 of 16 2x2 block states
	irrev_block_distinct_cnt:     u32, // strictly < 16 proves non-bijection
	frozen_exact_state_pm:        u32, // FEISTEL2X2 frozen rollout must be 1000
	plastic_w_mutated_cnt:        u32, // FEISTEL2X2_KEYED seeds with W_T != W_0 (must be 160)
	charged_log_t256_m0_bytes:    u64,
	charged_log_t256_m2_bytes:    u64,
	charged_log_t256_ratio_x100:  u64, // must be >= 400 (4.00x)
	charged_log_exact_state_pm:   u32, // must be 1000
	charged_log_credit_mismatches:u64, // must be 0
}

F5_Report :: struct {
	grid:                     [F5_NUM_HORIZONS][F5_NUM_ARCHS]F5_Cell_Row,
	audit:                    F5_Mode_Audit,
	min_byte_ratio_x100_ge256:u64, // min(M2, M3) reduction ratio x100 for T >= 256
	m2_all_exact_1000:        bool,
	m3_zero_credit_mismatch:  bool,
	m1_zero_credit_mismatch:  bool,
	m4_misses_early_credit:   bool,
	m5_inaccurate_parity:     bool,
	m6_irrev_fails:           bool,
	m2_pareto_over_m1:        bool, // at T >= 256: M2 < M1 on BOTH peak_bytes AND total_ops
	m3_pareto_over_m1:        bool, // at T >= 256: M3 < M1 on BOTH peak_bytes AND total_ops
	byte_reduction_gate:      pfa.Disposition,
	recon_parity_gate:        pfa.Disposition,
	counterexample_gate:      pfa.Disposition,
	overall_gate:             pfa.Disposition,
	ops:                      u64,
	receipt:                  pfa.Pfa_Receipt_64,
}

// Static BSS scratch tapes so `run_f5_palin_credit` stays strictly "contextless"
// without risking stack overflow on 4097-slot full-tape truth runs.
@(private)
g_f5_m0_tape: [F5_MAX_T + 1]F5_Snapshot
@(private)
g_f5_irrev_tape: [F5_MAX_T + 1]F5_Snapshot
@(private)
g_f5_input_log: [F5_MAX_T]u64

@(private)
f5_popcount64 :: #force_inline proc "contextless" (x: u64) -> u32 {
	v := x - ((x >> 1) & 0x5555_5555_5555_5555)
	v = (v & 0x3333_3333_3333_3333) + ((v >> 2) & 0x3333_3333_3333_3333)
	v = (v + (v >> 4)) & 0x0F0F_0F0F_0F0F_0F0F
	return u32((v * 0x0101_0101_0101_0101) >> 56)
}

@(private)
f5_planes_popcount :: #force_inline proc "contextless" (p: F5_Planes) -> u32 {
	return f5_popcount64(p[0]) + f5_popcount64(p[1]) + f5_popcount64(p[2]) + f5_popcount64(p[3])
}

@(private)
f5_planes_hamming :: #force_inline proc "contextless" (a, b: F5_Planes) -> u32 {
	return f5_planes_popcount(F5_Planes{a[0] ~ b[0], a[1] ~ b[1], a[2] ~ b[2], a[3] ~ b[3]})
}

@(private)
f5_snap_equal :: #force_inline proc "contextless" (a, b: F5_Snapshot) -> bool {
	return a.s == b.s && a.w == b.w && a.rng == b.rng
}

@(private)
f5_rotl64 :: #force_inline proc "contextless" (x: u64, $K: uint) -> u64 {
	return (x << K) | (x >> (64 - K))
}

@(private)
f5_rotr64 :: #force_inline proc "contextless" (x: u64, $K: uint) -> u64 {
	return (x >> K) | (x << (64 - K))
}

@(private)
f5_planes_rotl :: #force_inline proc "contextless" (p: F5_Planes, $K: uint) -> F5_Planes {
	return F5_Planes{f5_rotl64(p[0], K), f5_rotl64(p[1], K), f5_rotl64(p[2], K), f5_rotl64(p[3], K)}
}

@(private)
f5_planes_rotr :: #force_inline proc "contextless" (p: F5_Planes, $K: uint) -> F5_Planes {
	return F5_Planes{f5_rotr64(p[0], K), f5_rotr64(p[1], K), f5_rotr64(p[2], K), f5_rotr64(p[3], K)}
}

@(private)
f5_planes_xor :: #force_inline proc "contextless" (a, b: F5_Planes) -> F5_Planes {
	return F5_Planes{a[0] ~ b[0], a[1] ~ b[1], a[2] ~ b[2], a[3] ~ b[3]}
}

@(private)
f5_row_rot_r1 :: #force_inline proc "contextless" (x: u64) -> u64 {
	return ((x & 0xFEFE_FEFE_FEFE_FEFE) >> 1) | ((x & 0x0101_0101_0101_0101) << 7)
}

@(private)
f5_row_rot_l1 :: #force_inline proc "contextless" (x: u64) -> u64 {
	return ((x & 0x7F7F_7F7F_7F7F_7F7F) << 1) | ((x & 0x8080_8080_8080_8080) >> 7)
}

@(private)
f5_col_rot_d1 :: #force_inline proc "contextless" (x: u64) -> u64 {
	return (x >> 8) | (x << 56)
}

@(private)
f5_col_rot_u1 :: #force_inline proc "contextless" (x: u64) -> u64 {
	return (x << 8) | (x >> 56)
}

// Local 2x2 block laws:
//   - FEISTEL2X2: exact invertible 4-round nonlinear Feistel bijection
//   - IRREV_CLIP_OR: explicit bit-OR saturation counterexample (destroys bits)
@(private)
f5_local_2x2 :: #force_inline proc "contextless" ($LAW: F5_Law_Kind, $INVERSE: bool, a, b, c, d: u64) -> (u64, u64, u64, u64) {
	when LAW == .IRREV_CLIP_OR {
		when INVERSE {
			// Attempt inverse assuming Feistel structure; clipped OR bits cannot be recovered
			d1, a1, b1, c1 := a, b, c, d
			d0 := d1 ~ b1 ~ c1
			c0 := c1 ~ (a1 & b1)
			b0 := b1 ~ (c0 | a1)
			a0 := a1 ~ (b0 & c0) ~ d0
			return a0, b0, c0, d0
		} else {
			a1 := (a | (b & c)) ~ d
			b1 := b ~ (c | a1)
			c1 := c | (a1 & b1)
			d1 := d ~ b1 ~ c1
			return d1, a1, b1, c1
		}
	} else {
		when INVERSE {
			d1, a1, b1, c1 := a, b, c, d
			d0 := d1 ~ b1 ~ c1
			c0 := c1 ~ (a1 & b1)
			b0 := b1 ~ (c0 | a1)
			a0 := a1 ~ (b0 & c0) ~ d0
			return a0, b0, c0, d0
		} else {
			a1 := a ~ (b & c) ~ d
			b1 := b ~ (c | a1)
			c1 := c ~ (a1 & b1)
			d1 := d ~ b1 ~ c1
			return d1, a1, b1, c1
		}
	}
}

@(private)
f5_margolus_even :: #force_inline proc "contextless" ($LAW: F5_Law_Kind, $INVERSE: bool, p: F5_Planes) -> F5_Planes {
	a, b, c, d := f5_local_2x2(LAW, INVERSE, p[0], p[1], p[2], p[3])
	return F5_Planes{a, b, c, d}
}

@(private)
f5_margolus_odd :: #force_inline proc "contextless" ($LAW: F5_Law_Kind, $INVERSE: bool, p: F5_Planes) -> F5_Planes {
	a, b, c, d := f5_local_2x2(
		LAW,
		INVERSE,
		p[3],
		f5_row_rot_r1(p[2]),
		f5_col_rot_d1(p[1]),
		f5_row_rot_r1(f5_col_rot_d1(p[0])),
	)
	return F5_Planes{
		f5_col_rot_u1(f5_row_rot_l1(d)),
		f5_col_rot_u1(c),
		f5_row_rot_l1(b),
		a,
	}
}

@(private)
f5_margolus_step :: #force_inline proc "contextless" (law: F5_Law_Kind, inverse: bool, p: F5_Planes, phase: u8) -> F5_Planes {
	if law == .IRREV_CLIP_OR {
		if inverse {
			return f5_margolus_odd(.IRREV_CLIP_OR, true, p) if (phase & 1) != 0 else f5_margolus_even(.IRREV_CLIP_OR, true, p)
		}
		return f5_margolus_odd(.IRREV_CLIP_OR, false, p) if (phase & 1) != 0 else f5_margolus_even(.IRREV_CLIP_OR, false, p)
	}
	if inverse {
		return f5_margolus_odd(.FEISTEL2X2, true, p) if (phase & 1) != 0 else f5_margolus_even(.FEISTEL2X2, true, p)
	}
	return f5_margolus_odd(.FEISTEL2X2, false, p) if (phase & 1) != 0 else f5_margolus_even(.FEISTEL2X2, false, p)
}

@(private)
f5_derive_planes :: #force_inline proc "contextless" (seed_word: u64) -> (p: F5_Planes) {
	x := seed_word
	p[0] = pfa.pfa_splitmix64(&x)
	p[1] = pfa.pfa_splitmix64(&x)
	p[2] = pfa.pfa_splitmix64(&x)
	p[3] = pfa.pfa_splitmix64(&x)
	return p
}

@(private)
f5_derive_input :: #force_inline proc "contextless" (mode: F5_Input_Mode, rng_next, input_key, log_tok: u64) -> F5_Planes {
	src := log_tok if mode == .INPUT_CHARGED_LOG else (rng_next ~ input_key)
	raw := f5_derive_planes(src)
	// Sparse stimulus density (quarter mask) so plasticity gate W selectively modulates channels
	m0 := raw[0] & raw[1]
	m1 := raw[1] & raw[2]
	m2 := raw[2] & raw[3]
	m3 := raw[3] & raw[0]
	return F5_Planes{m0, m1, m2, m3}
}

// Forward single-tick step t -> t+1
@(private)
f5_step_forward :: proc "contextless" (
	law: F5_Law_Kind,
	in_mode: F5_Input_Mode,
	st: F5_Snapshot,
	t: u32,
	rule_key, input_key, log_tok: u64,
	ops: ^u64,
) -> (nxt: F5_Snapshot) {
	rng_next := st.rng + F5_WEYL_GAMMA
	inp := f5_derive_input(in_mode, rng_next, input_key, log_tok)
	phase := u8(t & 1)

	if law == .FEISTEL2X2 {
		// Frozen rollout: unkeyed Margolus step, frozen W
		s_pre := F5_Planes{
			st.s[0] ~ (inp[0] & st.w[0]),
			st.s[1] ~ (inp[1] & st.w[1]),
			st.s[2] ~ (inp[2] & st.w[2]),
			st.s[3] ~ (inp[3] & st.w[3]),
		}
		nxt.s = f5_margolus_step(.FEISTEL2X2, false, s_pre, phase)
		nxt.w = st.w
		nxt.rng = rng_next
		ops^ += F5_OP_FROZEN
		return nxt
	}

	rk := f5_derive_planes(rng_next ~ rule_key)
	s_pre := F5_Planes{
		st.s[0] ~ (inp[0] & (st.w[0] ~ rk[0])),
		st.s[1] ~ (inp[1] & (st.w[1] ~ rk[1])),
		st.s[2] ~ (inp[2] & (st.w[2] ~ rk[2])),
		st.s[3] ~ (inp[3] & (st.w[3] ~ rk[3])),
	}
	s_m := f5_margolus_step(law, false, s_pre, phase)
	nxt.s = f5_planes_xor(s_m, rk)

	// Activity-dependent online plastic delta computed from post-step S_next, input, and round key
	s_rot := f5_planes_rotl(nxt.s, 7)
	delta_w := F5_Planes{
		(nxt.s[0] & inp[0]) ~ s_rot[0] ~ rk[0],
		(nxt.s[1] & inp[1]) ~ s_rot[1] ~ rk[1],
		(nxt.s[2] & inp[2]) ~ s_rot[2] ~ rk[2],
		(nxt.s[3] & inp[3]) ~ s_rot[3] ~ rk[3],
	}
	w_rot := f5_planes_rotl(st.w, 5)
	if law == .IRREV_CLIP_OR {
		// Irreversible bit-OR saturation in low nibbles of plastic mask
		nxt.w = F5_Planes{
			(w_rot[0] | (delta_w[0] & 0x0F0F_0F0F_0F0F_0F0F)) ~ (delta_w[0] & 0xF0F0_F0F0_F0F0_F0F0),
			(w_rot[1] | (delta_w[1] & 0x0F0F_0F0F_0F0F_0F0F)) ~ (delta_w[1] & 0xF0F0_F0F0_F0F0_F0F0),
			(w_rot[2] | (delta_w[2] & 0x0F0F_0F0F_0F0F_0F0F)) ~ (delta_w[2] & 0xF0F0_F0F0_F0F0_F0F0),
			(w_rot[3] | (delta_w[3] & 0x0F0F_0F0F_0F0F_0F0F)) ~ (delta_w[3] & 0xF0F0_F0F0_F0F0_F0F0),
		}
	} else {
		nxt.w = f5_planes_xor(w_rot, delta_w)
	}
	nxt.rng = rng_next
	ops^ += F5_OP_STEP
	return nxt
}

// Reverse single-tick step t+1 -> t (zero history snapshots needed for reversible laws)
@(private)
f5_step_reverse :: proc "contextless" (
	law: F5_Law_Kind,
	in_mode: F5_Input_Mode,
	st: F5_Snapshot,
	t: u32,
	rule_key, input_key, log_tok: u64,
	ops: ^u64,
) -> (prev: F5_Snapshot) {
	// At start of reverse step t+1 -> t, st.rng IS rng_{t+1}
	inp := f5_derive_input(in_mode, st.rng, input_key, log_tok)
	phase := u8(t & 1)

	if law == .FEISTEL2X2 {
		s_pre := f5_margolus_step(.FEISTEL2X2, true, st.s, phase)
		prev.s = F5_Planes{
			s_pre[0] ~ (inp[0] & st.w[0]),
			s_pre[1] ~ (inp[1] & st.w[1]),
			s_pre[2] ~ (inp[2] & st.w[2]),
			s_pre[3] ~ (inp[3] & st.w[3]),
		}
		prev.w = st.w
		prev.rng = st.rng - F5_WEYL_GAMMA
		ops^ += F5_OP_FROZEN
		return prev
	}

	rk := f5_derive_planes(st.rng ~ rule_key)
	s_rot := f5_planes_rotl(st.s, 7)
	delta_w := F5_Planes{
		(st.s[0] & inp[0]) ~ s_rot[0] ~ rk[0],
		(st.s[1] & inp[1]) ~ s_rot[1] ~ rk[1],
		(st.s[2] & inp[2]) ~ s_rot[2] ~ rk[2],
		(st.s[3] & inp[3]) ~ s_rot[3] ~ rk[3],
	}
	w_unrot := f5_planes_xor(st.w, delta_w)
	prev.w = f5_planes_rotr(w_unrot, 5)

	s_m := f5_planes_xor(st.s, rk)
	s_pre := f5_margolus_step(law, true, s_m, phase)
	prev.s = F5_Planes{
		s_pre[0] ~ (inp[0] & (prev.w[0] ~ rk[0])),
		s_pre[1] ~ (inp[1] & (prev.w[1] ~ rk[1])),
		s_pre[2] ~ (inp[2] & (prev.w[2] ~ rk[2])),
		s_pre[3] ~ (inp[3] & (prev.w[3] ~ rk[3])),
	}
	prev.rng = st.rng - F5_WEYL_GAMMA
	ops^ += F5_OP_STEP
	return prev
}

@(private)
f5_readout_error :: #force_inline proc "contextless" (s, target: F5_Planes, ops: ^u64) -> i64 {
	ops^ += F5_OP_READOUT
	return i64(f5_planes_hamming(s, target))
}

@(private)
f5_eval_counterfactual_credit :: proc "contextless" (
	law: F5_Law_Kind,
	in_mode: F5_Input_Mode,
	snap_t: F5_Snapshot,
	t: u32,
	horizon: u32,
	base_err: i64,
	target: F5_Planes,
	rule_key, input_key: u64,
	ops: ^u64,
) -> i64 {
	cf := snap_t
	bit := uint(t & 63)
	cf.s[0] ~= (u64(1) << bit)
	ops^ += F5_OP_SNAP_COPY + 1
	for k := t; k < horizon; k += 1 {
		tok := g_f5_input_log[k] if in_mode == .INPUT_CHARGED_LOG else u64(0)
		cf = f5_step_forward(law, in_mode, cf, k, rule_key, input_key, tok, ops)
	}
	cf_err := f5_readout_error(cf.s, target, ops)
	return cf_err - base_err
}

@(private)
f5_query_ticks :: proc "contextless" (horizon: u32) -> [F5_QUERY_K]u32 {
	switch horizon {
	case 16:   return [F5_QUERY_K]u32{0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15}
	case 64:   return [F5_QUERY_K]u32{0, 1, 2, 4, 8, 16, 24, 32, 40, 48, 56, 57, 59, 61, 62, 63}
	case 256:  return [F5_QUERY_K]u32{0, 1, 3, 7, 15, 31, 63, 127, 191, 223, 248, 249, 251, 253, 254, 255}
	case 1024: return [F5_QUERY_K]u32{0, 1, 7, 31, 63, 127, 255, 511, 767, 895, 1016, 1017, 1019, 1021, 1022, 1023}
	case:      return [F5_QUERY_K]u32{0, 1, 15, 63, 255, 511, 1023, 2047, 3071, 3583, 4088, 4089, 4091, 4093, 4094, 4095}
	}
}

@(private)
f5_ckpt_geom :: proc "contextless" (horizon: u32) -> (stride: u32, shift: uint, n_ckpts: u64) {
	switch horizon {
	case 16:   return 4,  2, 5
	case 64:   return 8,  3, 9
	case 256:  return 16, 4, 17
	case 1024: return 32, 5, 33
	case:      return 64, 6, 65
	}
}

@(private)
f5_arch_peak_bytes :: proc "contextless" (arch: F5_Arch_Id, horizon: u32, in_mode: F5_Input_Mode) -> u64 {
	snap_b := u64(size_of(F5_Snapshot)) // 72 B
	key_cfg_b := u64(24)                // rule_key (8) + input_key (8) + tick (4) + cfg (4)
	scratch_b := snap_b                 // 72 B
	credit_b := u64(F5_QUERY_K * size_of(i64)) // 128 B
	log_b := u64(horizon) * 8 if in_mode == .INPUT_CHARGED_LOG else u64(0)

	switch arch {
	case .M0_FULL_TAPE:
		return (u64(horizon) + 1) * snap_b + key_cfg_b + scratch_b + credit_b + log_b
	case .M1_CHECKPOINT_RECOMP:
		_, _, n_ck := f5_ckpt_geom(horizon)
		return n_ck * snap_b + key_cfg_b + 2 * scratch_b + credit_b + log_b
	case .M2_INVERSE_RECON:
		// Zero intermediate snapshots: final (S_T, W_T, rng_T) + keys + 1 scratch + charged log if any
		return snap_b + key_cfg_b + scratch_b + log_b
	case .M3_COUNTERFACTUAL_CREDIT:
		return snap_b + key_cfg_b + scratch_b + credit_b + log_b
	case .M4_TRUNCATED_TRACE:
		w := u64(F5_TRUNC_WIN) if horizon >= F5_TRUNC_WIN else u64(horizon)
		trunc_log := w * 8 if in_mode == .INPUT_CHARGED_LOG else u64(0)
		return w * snap_b + key_cfg_b + scratch_b + credit_b + trunc_log
	case .M5_FWD_ELIGIBILITY:
		// Current snapshot + 64 x i32 exponential eligibility bins (256 B) + keys + credit buffer
		return snap_b + key_cfg_b + 256 + credit_b
	case .M6_IRREV_OVERWRITE_NEG:
		return snap_b + key_cfg_b + scratch_b + credit_b + log_b
	}
	return 0
}

// Exhaustive 16-state 2x2 bijection check on FEISTEL2X2 vs IRREV_CLIP_OR
@(private)
f5_audit_2x2_bijection :: proc "contextless" () -> (feistel_ok: u32, irrev_distinct: u32) {
	seen_f: [16]bool
	seen_i: [16]bool
	for v in u64(0) ..< 16 {
		a := v & 1
		b := (v >> 1) & 1
		c := (v >> 2) & 1
		d := (v >> 3) & 1
		fa, fb, fc, fd := f5_local_2x2(.FEISTEL2X2, false, a, b, c, d)
		ia, ib, ic, id := f5_local_2x2(.FEISTEL2X2, true, fa, fb, fc, fd)
		if ia == a && ib == b && ic == c && id == d {
			fidx := (fa & 1) | ((fb & 1) << 1) | ((fc & 1) << 2) | ((fd & 1) << 3)
			if !seen_f[fidx] {
				seen_f[fidx] = true
				feistel_ok += 1
			}
		}
		ra, rb, rc, rd := f5_local_2x2(.IRREV_CLIP_OR, false, a, b, c, d)
		ridx := (ra & 1) | ((rb & 1) << 1) | ((rc & 1) << 2) | ((rd & 1) << 3)
		if !seen_i[ridx] {
			seen_i[ridx] = true
			irrev_distinct += 1
		}
	}
	return
}

// Audit secondary modes: frozen FEISTEL2X2 and explicitly charged INPUT_CHARGED_LOG
@(private)
f5_audit_modes :: proc "contextless" (rep: ^F5_Report, ops: ^u64) {
	fb, idist := f5_audit_2x2_bijection()
	rep.audit.feistel_block_bijective_cnt = fb
	rep.audit.irrev_block_distinct_cnt = idist

	// 1. Frozen FEISTEL2X2 rollout across 32 dev seeds at T=256
	T_FRZ :: u32(256)
	frz_hits: u64 = 0
	frz_tot: u64 = 0
	for sd := 0; sd < F5_DEV_SEEDS; sd += 1 {
		seed := F5_SEED_BASE + u64(sd) * 0xBF58_476D_1CE4_E5B9
		rng := seed
		init := F5_Snapshot{
			s   = f5_derive_planes(pfa.pfa_splitmix64(&rng)),
			w   = f5_derive_planes(pfa.pfa_splitmix64(&rng)),
			rng = rng,
		}
		rkey := pfa.pfa_splitmix64(&rng)
		ikey := pfa.pfa_splitmix64(&rng)
		g_f5_m0_tape[0] = init
		for t := u32(0); t < T_FRZ; t += 1 {
			g_f5_m0_tape[t + 1] = f5_step_forward(.FEISTEL2X2, .INPUT_PRNG_KEYED, g_f5_m0_tape[t], t, rkey, ikey, 0, ops)
		}
		cur := g_f5_m0_tape[T_FRZ]
		for t := i32(T_FRZ) - 1; t >= 0; t -= 1 {
			cur = f5_step_reverse(.FEISTEL2X2, .INPUT_PRNG_KEYED, cur, u32(t), rkey, ikey, 0, ops)
			if f5_snap_equal(cur, g_f5_m0_tape[t]) { frz_hits += 1 }
			frz_tot += 1
		}
	}
	rep.audit.frozen_exact_state_pm = pfa.pfa_permille(frz_hits, frz_tot)

	// 2. Explicitly charged INPUT_CHARGED_LOG at T=256 across 32 dev seeds
	T_LOG :: u32(256)
	queries := f5_query_ticks(T_LOG)
	log_hits: u64 = 0
	log_tot: u64 = 0
	log_cmis: u64 = 0
	for sd := 0; sd < F5_DEV_SEEDS; sd += 1 {
		seed := (F5_SEED_BASE ~ 0xA5A5_5A5A) + u64(sd) * 0x94D0_49BB_1331_11EB
		rng := seed
		init := F5_Snapshot{
			s   = f5_derive_planes(pfa.pfa_splitmix64(&rng)),
			w   = f5_derive_planes(pfa.pfa_splitmix64(&rng)),
			rng = rng,
		}
		target := f5_derive_planes(pfa.pfa_splitmix64(&rng))
		rkey := pfa.pfa_splitmix64(&rng)
		for t := u32(0); t < T_LOG; t += 1 {
			g_f5_input_log[t] = pfa.pfa_splitmix64(&rng)
		}
		g_f5_m0_tape[0] = init
		for t := u32(0); t < T_LOG; t += 1 {
			g_f5_m0_tape[t + 1] = f5_step_forward(.FEISTEL2X2_KEYED, .INPUT_CHARGED_LOG, g_f5_m0_tape[t], t, rkey, 0, g_f5_input_log[t], ops)
		}
		base_err := f5_readout_error(g_f5_m0_tape[T_LOG].s, target, ops)
		ref_c: [F5_QUERY_K]i64
		for qi := 0; qi < F5_QUERY_K; qi += 1 {
			qt := queries[qi]
			ref_c[qi] = f5_eval_counterfactual_credit(.FEISTEL2X2_KEYED, .INPUT_CHARGED_LOG, g_f5_m0_tape[qt], qt, T_LOG, base_err, target, rkey, 0, ops)
		}

		cur := g_f5_m0_tape[T_LOG]
		q_idx := F5_QUERY_K - 1
		for t := i32(T_LOG) - 1; t >= 0; t -= 1 {
			ut := u32(t)
			cur = f5_step_reverse(.FEISTEL2X2_KEYED, .INPUT_CHARGED_LOG, cur, ut, rkey, 0, g_f5_input_log[ut], ops)
			if f5_snap_equal(cur, g_f5_m0_tape[ut]) { log_hits += 1 }
			log_tot += 1
			if q_idx >= 0 && ut == queries[q_idx] {
				cm3 := f5_eval_counterfactual_credit(.FEISTEL2X2_KEYED, .INPUT_CHARGED_LOG, cur, ut, T_LOG, base_err, target, rkey, 0, ops)
				if cm3 != ref_c[q_idx] { log_cmis += 1 }
				q_idx -= 1
			}
		}
	}
	m0_lb := f5_arch_peak_bytes(.M0_FULL_TAPE, T_LOG, .INPUT_CHARGED_LOG)
	m2_lb := f5_arch_peak_bytes(.M2_INVERSE_RECON, T_LOG, .INPUT_CHARGED_LOG)
	r_x100, _ := pfa.pfa_div_u64(m0_lb * 100, m2_lb)
	rep.audit.charged_log_t256_m0_bytes = m0_lb
	rep.audit.charged_log_t256_m2_bytes = m2_lb
	rep.audit.charged_log_t256_ratio_x100 = r_x100
	rep.audit.charged_log_exact_state_pm = pfa.pfa_permille(log_hits, log_tot)
	rep.audit.charged_log_credit_mismatches = log_cmis
}

@(private)
F5_Accum :: struct {
	fwd_ops:           u64,
	rev_ops:           u64,
	recomp_ops:        u64,
	credit_ops:        u64,
	dev_state_hits:    u64,
	dev_state_tot:     u64,
	conf_state_hits:   u64,
	conf_state_tot:    u64,
	conf_bit_err_sum:  u64,
	conf_queries:      u64,
	dev_cmis:          u64,
	conf_cmis:         u64,
	conf_abs_err_sum:  u64,
	early_hits:        u64,
}

run_f5_palin_credit :: proc "contextless" (rep: ^F5_Report) {
	rep^ = {}
	total_ops: u64 = 0

	// 1. Run secondary mode & bijection audits
	f5_audit_modes(rep, &total_ops)

	// 2. Main 7-architecture x 5-horizon x (32 dev + 128 conf) benchmark
	plastic_mutated_T256: u32 = 0

	for hi := 0; hi < F5_NUM_HORIZONS; hi += 1 {
		horizon := F5_HORIZONS[hi]
		queries := f5_query_ticks(horizon)
		_, b_shift, _ := f5_ckpt_geom(horizon)
		b_mask := (u32(1) << b_shift) - 1

		acc: [F5_NUM_ARCHS]F5_Accum

		for sd := 0; sd < F5_TOT_SEEDS; sd += 1 {
			is_conf := (sd >= F5_DEV_SEEDS)
			seed := F5_SEED_BASE + u64(sd) * 0x9E37_79B9_7F4A_7C15 + u64(hi) * 0xD1B5_4A32_D192_ED03
			rng := seed
			init := F5_Snapshot{
				s   = f5_derive_planes(pfa.pfa_splitmix64(&rng)),
				w   = f5_derive_planes(pfa.pfa_splitmix64(&rng)),
				rng = rng,
			}
			target := f5_derive_planes(pfa.pfa_splitmix64(&rng))
			rkey := pfa.pfa_splitmix64(&rng)
			ikey := pfa.pfa_splitmix64(&rng)

			// ── A) Forward evolution for reversible FEISTEL2X2_KEYED + M0 tape + M1 ckpts + M5 elig ──
			ckpts: [F5_MAX_CKPTS]F5_Snapshot
			m5_elig: [64]i32
			m0_fwd_ops: u64 = 0
			m1_fwd_ops: u64 = 0
			m2_fwd_ops: u64 = 0
			m4_fwd_ops: u64 = 0
			m5_fwd_ops: u64 = 0

			g_f5_m0_tape[0] = init
			ckpts[0] = init
			m0_fwd_ops += F5_OP_SNAP_COPY
			m1_fwd_ops += F5_OP_SNAP_COPY

			for t := u32(0); t < horizon; t += 1 {
				step_op: u64 = 0
				nxt := f5_step_forward(.FEISTEL2X2_KEYED, .INPUT_PRNG_KEYED, g_f5_m0_tape[t], t, rkey, ikey, 0, &step_op)
				g_f5_m0_tape[t + 1] = nxt

				// Charge identical forward dynamics ops across M0..M4 (M5 adds elig tick)
				m0_fwd_ops += step_op + F5_OP_SNAP_COPY
				m1_fwd_ops += step_op
				m2_fwd_ops += step_op
				m4_fwd_ops += step_op + F5_OP_SNAP_COPY
				m5_fwd_ops += step_op + F5_OP_ELIG_TICK

				if ((t + 1) & b_mask) == 0 {
					ckpts[(t + 1) >> b_shift] = nxt
					m1_fwd_ops += F5_OP_SNAP_COPY
				}

				// M5 forward exponential eligibility trace (decay 0.75 per tick, integer shifts)
				for b := 0; b < 64; b += 1 {
					m5_elig[b] -= (m5_elig[b] >> 2)
				}
				ch := uint(t & 63)
				act := i32(64) if ((nxt.s[0] >> ch) & 1) != ((target[0] >> ch) & 1) else i32(-64)
				m5_elig[ch] += act
			}

			if horizon == 256 && g_f5_m0_tape[horizon].w != init.w {
				plastic_mutated_T256 += 1
			}

			base_err := f5_readout_error(g_f5_m0_tape[horizon].s, target, &m0_fwd_ops)
			if is_conf {
				acc[0].fwd_ops += m0_fwd_ops
				acc[1].fwd_ops += m1_fwd_ops
				acc[2].fwd_ops += m2_fwd_ops
				acc[3].fwd_ops += m2_fwd_ops
				acc[4].fwd_ops += m4_fwd_ops
				acc[5].fwd_ops += m5_fwd_ops
			}

			// ── B) M0_FULL_TAPE: Reference truth states & counterfactual credit ──
			ref_credit: [F5_QUERY_K]i64
			m0_cred_ops: u64 = 0
			for qi := 0; qi < F5_QUERY_K; qi += 1 {
				qt := queries[qi]
				ref_credit[qi] = f5_eval_counterfactual_credit(
					.FEISTEL2X2_KEYED, .INPUT_PRNG_KEYED,
					g_f5_m0_tape[qt], qt, horizon, base_err, target, rkey, ikey, &m0_cred_ops,
				)
			}
			if is_conf {
				acc[0].credit_ops += m0_cred_ops
				acc[0].conf_state_hits += u64(horizon)
				acc[0].conf_state_tot += u64(horizon)
				acc[0].conf_queries += F5_QUERY_K
				for qi := 0; qi < F5_QUERY_K; qi += 1 {
					if queries[qi] + F5_TRUNC_WIN < horizon && ref_credit[qi] != 0 {
						acc[0].early_hits += 1
					}
				}
			} else {
				acc[0].dev_state_hits += u64(horizon)
				acc[0].dev_state_tot += u64(horizon)
			}

			// ── C) M1_CHECKPOINT_RECOMP: Recompute from sqrt(T) checkpoints & compare ──
			m1_rec_ops: u64 = 0
			m1_cred_ops: u64 = 0
			q_idx := F5_QUERY_K - 1
			for t := i32(horizon) - 1; t >= 0; t -= 1 {
				ut := u32(t)
				c_idx := ut >> b_shift
				c_start := c_idx << b_shift
				rec := ckpts[c_idx]
				m1_rec_ops += F5_OP_SNAP_COPY
				for k := c_start; k < ut; k += 1 {
					rec = f5_step_forward(.FEISTEL2X2_KEYED, .INPUT_PRNG_KEYED, rec, k, rkey, ikey, 0, &m1_rec_ops)
				}
				exact := f5_snap_equal(rec, g_f5_m0_tape[ut])
				if is_conf {
					if exact { acc[1].conf_state_hits += 1 }
					acc[1].conf_state_tot += 1
					acc[1].conf_bit_err_sum += u64(f5_planes_hamming(rec.s, g_f5_m0_tape[ut].s))
				} else {
					if exact { acc[1].dev_state_hits += 1 }
					acc[1].dev_state_tot += 1
				}
				if q_idx >= 0 && ut == queries[q_idx] {
					c1 := f5_eval_counterfactual_credit(
						.FEISTEL2X2_KEYED, .INPUT_PRNG_KEYED,
						rec, ut, horizon, base_err, target, rkey, ikey, &m1_cred_ops,
					)
					diff := pfa.pfa_abs_i64(c1 - ref_credit[q_idx])
					if is_conf {
						acc[1].conf_queries += 1
						if c1 != ref_credit[q_idx] { acc[1].conf_cmis += 1 }
						acc[1].conf_abs_err_sum += diff
						if ut + F5_TRUNC_WIN < horizon && c1 == ref_credit[q_idx] && ref_credit[q_idx] != 0 {
							acc[1].early_hits += 1
						}
					} else {
						if c1 != ref_credit[q_idx] { acc[1].dev_cmis += 1 }
					}
					q_idx -= 1
				}
			}
			if is_conf {
				acc[1].recomp_ops += m1_rec_ops
				acc[1].credit_ops += m1_cred_ops
			}

			// ── D) M2_INVERSE_RECON & M3_COUNTERFACTUAL_CREDIT: Exact backward rewind from S_T ──
			cur := g_f5_m0_tape[horizon]
			m2_rev_ops: u64 = 0
			m3_cred_ops: u64 = 0
			q_idx = F5_QUERY_K - 1
			for t := i32(horizon) - 1; t >= 0; t -= 1 {
				ut := u32(t)
				cur = f5_step_reverse(.FEISTEL2X2_KEYED, .INPUT_PRNG_KEYED, cur, ut, rkey, ikey, 0, &m2_rev_ops)
				exact := f5_snap_equal(cur, g_f5_m0_tape[ut])
				if is_conf {
					if exact {
						acc[2].conf_state_hits += 1
						acc[3].conf_state_hits += 1
					}
					acc[2].conf_state_tot += 1
					acc[3].conf_state_tot += 1
					herr := u64(f5_planes_hamming(cur.s, g_f5_m0_tape[ut].s))
					acc[2].conf_bit_err_sum += herr
					acc[3].conf_bit_err_sum += herr
				} else {
					if exact {
						acc[2].dev_state_hits += 1
						acc[3].dev_state_hits += 1
					}
					acc[2].dev_state_tot += 1
					acc[3].dev_state_tot += 1
				}
				if q_idx >= 0 && ut == queries[q_idx] {
					c3 := f5_eval_counterfactual_credit(
						.FEISTEL2X2_KEYED, .INPUT_PRNG_KEYED,
						cur, ut, horizon, base_err, target, rkey, ikey, &m3_cred_ops,
					)
					diff := pfa.pfa_abs_i64(c3 - ref_credit[q_idx])
					if is_conf {
						acc[3].conf_queries += 1
						if c3 != ref_credit[q_idx] { acc[3].conf_cmis += 1 }
						acc[3].conf_abs_err_sum += diff
						if ut + F5_TRUNC_WIN < horizon && c3 == ref_credit[q_idx] && ref_credit[q_idx] != 0 {
							acc[3].early_hits += 1
						}
					} else {
						if c3 != ref_credit[q_idx] { acc[3].dev_cmis += 1 }
					}
					q_idx -= 1
				}
			}
			if is_conf {
				acc[2].rev_ops += m2_rev_ops
				acc[3].rev_ops += m2_rev_ops
				acc[3].credit_ops += m3_cred_ops
			}

			// ── E) M4_TRUNCATED_TRACE: Only retains last 8 ticks [T-8 .. T-1] ──
			m4_cred_ops: u64 = 0
			m4_trunc_start := horizon - F5_TRUNC_WIN if horizon > F5_TRUNC_WIN else u32(0)
			if is_conf {
				acc[4].conf_state_hits += u64(horizon - m4_trunc_start)
				acc[4].conf_state_tot += u64(horizon)
				// Unretained ticks [0 .. m4_trunc_start - 1] default to 0 state (approx 128 bit errors/tick)
				for ut := u32(0); ut < m4_trunc_start; ut += 1 {
					acc[4].conf_bit_err_sum += u64(f5_planes_popcount(g_f5_m0_tape[ut].s))
				}
			} else {
				acc[4].dev_state_hits += u64(horizon - m4_trunc_start)
				acc[4].dev_state_tot += u64(horizon)
			}
			for qi := 0; qi < F5_QUERY_K; qi += 1 {
				qt := queries[qi]
				c4: i64 = 0
				if qt >= m4_trunc_start {
					c4 = f5_eval_counterfactual_credit(
						.FEISTEL2X2_KEYED, .INPUT_PRNG_KEYED,
						g_f5_m0_tape[qt], qt, horizon, base_err, target, rkey, ikey, &m4_cred_ops,
					)
				}
				diff := pfa.pfa_abs_i64(c4 - ref_credit[qi])
				if is_conf {
					acc[4].conf_queries += 1
					if c4 != ref_credit[qi] { acc[4].conf_cmis += 1 }
					acc[4].conf_abs_err_sum += diff
				} else {
					if c4 != ref_credit[qi] { acc[4].dev_cmis += 1 }
				}
			}
			if is_conf { acc[4].credit_ops += m4_cred_ops }

			// ── F) M5_FWD_ELIGIBILITY: Exponential linear eligibility trace ──
			m5_cred_ops: u64 = 0
			err_bias := base_err - 128
			for qi := 0; qi < F5_QUERY_K; qi += 1 {
				qt := queries[qi]
				age := horizon - 1 - qt
				ch := uint(qt & 63)
				// Approximate exponential decay 2^-(age >> 2) with zero floats
				shift := uint(age >> 2)
				c5: i64 = 0
				if shift < 16 {
					raw := (i64(m5_elig[ch]) * err_bias) >> (shift + 4)
					c5 = raw
				}
				m5_cred_ops += 6
				diff := pfa.pfa_abs_i64(c5 - ref_credit[qi])
				if is_conf {
					acc[5].conf_queries += 1
					if c5 != ref_credit[qi] { acc[5].conf_cmis += 1 }
					acc[5].conf_abs_err_sum += diff
					if qt + F5_TRUNC_WIN < horizon && c5 == ref_credit[qi] && ref_credit[qi] != 0 {
						acc[5].early_hits += 1
					}
				} else {
					if c5 != ref_credit[qi] { acc[5].dev_cmis += 1 }
				}
			}
			if is_conf {
				// M5 retains no past states at all
				acc[5].conf_state_tot += u64(horizon)
				acc[5].credit_ops += m5_cred_ops
				for ut := u32(0); ut < horizon; ut += 1 {
					acc[5].conf_bit_err_sum += u64(f5_planes_hamming(g_f5_m0_tape[horizon].s, g_f5_m0_tape[ut].s))
				}
			} else {
				acc[5].dev_state_tot += u64(horizon)
			}

			// ── G) M6_IRREV_OVERWRITE_NEG: Irreversible IRREV_CLIP_OR rewind counterexample ──
			m6_fwd_ops: u64 = 0
			m6_rev_ops: u64 = 0
			m6_cred_ops: u64 = 0
			g_f5_irrev_tape[0] = init
			for t := u32(0); t < horizon; t += 1 {
				g_f5_irrev_tape[t + 1] = f5_step_forward(.IRREV_CLIP_OR, .INPUT_PRNG_KEYED, g_f5_irrev_tape[t], t, rkey, ikey, 0, &m6_fwd_ops)
			}
			irrev_base_err := f5_readout_error(g_f5_irrev_tape[horizon].s, target, &m6_fwd_ops)
			irrev_ref_c: [F5_QUERY_K]i64
			for qi := 0; qi < F5_QUERY_K; qi += 1 {
				qt := queries[qi]
				irrev_ref_c[qi] = f5_eval_counterfactual_credit(
					.IRREV_CLIP_OR, .INPUT_PRNG_KEYED,
					g_f5_irrev_tape[qt], qt, horizon, irrev_base_err, target, rkey, ikey, &m6_cred_ops,
				)
			}
			cur_ir := g_f5_irrev_tape[horizon]
			q_idx = F5_QUERY_K - 1
			for t := i32(horizon) - 1; t >= 0; t -= 1 {
				ut := u32(t)
				cur_ir = f5_step_reverse(.IRREV_CLIP_OR, .INPUT_PRNG_KEYED, cur_ir, ut, rkey, ikey, 0, &m6_rev_ops)
				exact_ir := f5_snap_equal(cur_ir, g_f5_irrev_tape[ut])
				if is_conf {
					if exact_ir { acc[6].conf_state_hits += 1 }
					acc[6].conf_state_tot += 1
					acc[6].conf_bit_err_sum += u64(f5_planes_hamming(cur_ir.s, g_f5_irrev_tape[ut].s))
				} else {
					if exact_ir { acc[6].dev_state_hits += 1 }
					acc[6].dev_state_tot += 1
				}
				if q_idx >= 0 && ut == queries[q_idx] {
					c6 := f5_eval_counterfactual_credit(
						.IRREV_CLIP_OR, .INPUT_PRNG_KEYED,
						cur_ir, ut, horizon, irrev_base_err, target, rkey, ikey, &m6_cred_ops,
					)
					diff := pfa.pfa_abs_i64(c6 - irrev_ref_c[q_idx])
					if is_conf {
						acc[6].conf_queries += 1
						if c6 != irrev_ref_c[q_idx] { acc[6].conf_cmis += 1 }
						acc[6].conf_abs_err_sum += diff
					} else {
						if c6 != irrev_ref_c[q_idx] { acc[6].dev_cmis += 1 }
					}
					q_idx -= 1
				}
			}
			if is_conf {
				acc[6].fwd_ops += m6_fwd_ops
				acc[6].rev_ops += m6_rev_ops
				acc[6].credit_ops += m6_cred_ops
			}
		}

		m0_b := f5_arch_peak_bytes(.M0_FULL_TAPE, horizon, .INPUT_PRNG_KEYED)
		for ai := 0; ai < F5_NUM_ARCHS; ai += 1 {
			arch := F5_Arch_Id(ai)
			row := &rep.grid[hi][ai]
			a := &acc[ai]
			pb := f5_arch_peak_bytes(arch, horizon, .INPUT_PRNG_KEYED)
			ratio_x100, _ := pfa.pfa_div_u64(m0_b * 100, pb)
			tot_o := a.fwd_ops + a.rev_ops + a.recomp_ops + a.credit_ops
			mean_o, _ := pfa.pfa_div_u64(tot_o, F5_CONF_SEEDS)
			bit_err_q8, _ := pfa.pfa_div_u64(a.conf_bit_err_sum << 8, a.conf_state_tot)
			mae_q8 := i64(0)
			if a.conf_queries > 0 {
				q, _ := pfa.pfa_div_u64(a.conf_abs_err_sum << 8, a.conf_queries)
				mae_q8 = i64(q)
			}

			row.horizon              = horizon
			row.arch                 = arch
			row.law                  = .IRREV_CLIP_OR if arch == .M6_IRREV_OVERWRITE_NEG else .FEISTEL2X2_KEYED
			row.n_dev                = F5_DEV_SEEDS
			row.n_conf               = F5_CONF_SEEDS
			row.peak_bytes           = pb
			row.m0_ref_bytes         = m0_b
			row.byte_ratio_x100      = ratio_x100
			row.fwd_ops              = a.fwd_ops
			row.rev_ops              = a.rev_ops
			row.recomp_ops           = a.recomp_ops
			row.credit_ops           = a.credit_ops
			row.total_ops            = tot_o
			row.mean_total_ops       = mean_o
			row.exact_state_pm       = pfa.pfa_permille(a.conf_state_hits, a.conf_state_tot)
			row.dev_exact_state_pm   = pfa.pfa_permille(a.dev_state_hits, a.dev_state_tot)
			row.mean_bit_err_q8      = i64(bit_err_q8)
			row.credit_queries       = a.conf_queries
			row.credit_mismatches    = a.conf_cmis
			row.dev_credit_mismatches= a.dev_cmis
			row.credit_mae_q8        = mae_q8
			row.early_credit_hits    = a.early_hits
			row.credit_evaluated     = (arch != .M2_INVERSE_RECON)

			total_ops += tot_o
		}
	}

	rep.audit.plastic_w_mutated_cnt = plastic_mutated_T256

	// 3. Evaluate qualification gates honestly
	min_ratio: u64 = max(u64)
	m2_exact_all := true
	m3_exact_all := true
	m3_zero_mis := true
	m1_zero_mis := true
	m4_misses := true
	m5_inacc := true
	m6_fails := true
	m2_pareto := true
	m3_pareto := true

	for hi := 0; hi < F5_NUM_HORIZONS; hi += 1 {
		r1 := rep.grid[hi][1]
		r2 := rep.grid[hi][2]
		r3 := rep.grid[hi][3]
		r4 := rep.grid[hi][4]
		r5 := rep.grid[hi][5]
		r6 := rep.grid[hi][6]

		if r2.exact_state_pm != 1000 || r2.dev_exact_state_pm != 1000 { m2_exact_all = false }
		if r3.exact_state_pm != 1000 || r3.dev_exact_state_pm != 1000 { m3_exact_all = false }
		if r3.credit_mismatches != 0 || r3.dev_credit_mismatches != 0 { m3_zero_mis = false }
		if r1.credit_mismatches != 0 || r1.dev_credit_mismatches != 0 || r1.exact_state_pm != 1000 { m1_zero_mis = false }
		if r6.exact_state_pm >= 500 || r6.mean_bit_err_q8 == 0 || r6.credit_mismatches == 0 { m6_fails = false }
		if r5.credit_mismatches == 0 || r5.credit_mae_q8 == 0 { m5_inacc = false }

		if F5_HORIZONS[hi] >= 256 {
			if r2.byte_ratio_x100 < min_ratio { min_ratio = r2.byte_ratio_x100 }
			if r3.byte_ratio_x100 < min_ratio { min_ratio = r3.byte_ratio_x100 }
			if r4.credit_mismatches == 0 || r4.early_credit_hits != 0 { m4_misses = false }
			if !(r2.peak_bytes < r1.peak_bytes && r2.total_ops < r1.total_ops) { m2_pareto = false }
			if !(r3.peak_bytes < r1.peak_bytes && r3.total_ops < r1.total_ops) { m3_pareto = false }
		}
	}

	rep.min_byte_ratio_x100_ge256 = min_ratio
	rep.m2_all_exact_1000         = m2_exact_all
	rep.m3_zero_credit_mismatch   = m3_zero_mis
	rep.m1_zero_credit_mismatch   = m1_zero_mis
	rep.m4_misses_early_credit    = m4_misses
	rep.m5_inaccurate_parity      = m5_inacc
	rep.m6_irrev_fails            = m6_fails
	rep.m2_pareto_over_m1         = m2_pareto
	rep.m3_pareto_over_m1         = m3_pareto

	byte_ok := (min_ratio >= 400) && (rep.audit.charged_log_t256_ratio_x100 >= 400)
	recon_ok := m2_exact_all && m3_exact_all && m3_zero_mis && m1_zero_mis &&
		(rep.audit.frozen_exact_state_pm == 1000) &&
		(rep.audit.charged_log_exact_state_pm == 1000) &&
		(rep.audit.charged_log_credit_mismatches == 0) &&
		(rep.audit.plastic_w_mutated_cnt == F5_TOT_SEEDS)
	cex_ok := m4_misses && m5_inacc && m6_fails &&
		(rep.audit.feistel_block_bijective_cnt == 16) &&
		(rep.audit.irrev_block_distinct_cnt < 16)

	rep.byte_reduction_gate = .PASS if byte_ok else .FAIL
	rep.recon_parity_gate   = .PASS if recon_ok else .FAIL
	rep.counterexample_gate = .PASS if cex_ok else .FAIL
	rep.overall_gate        = .PASS if (byte_ok && recon_ok && cex_ok && m2_pareto && m3_pareto) else .FAIL
	rep.ops = total_ops

	// 4. Seal 64-byte receipt using T=4096 M3 metrics
	t4096_m3 := rep.grid[F5_NUM_HORIZONS - 1][3]
	dig := u64(0xF500_2026_0000_0001)
	for hi in 0 ..< F5_NUM_HORIZONS {
		for ai in 0 ..< F5_NUM_ARCHS {
			r := rep.grid[hi][ai]
			pfa.pfa_fnv_mix(&dig, r.peak_bytes)
			pfa.pfa_fnv_mix(&dig, u64(r.exact_state_pm))
			pfa.pfa_fnv_mix(&dig, r.credit_mismatches)
		}
	}
	rep.receipt = pfa.Pfa_Receipt_64{
		magic     = pfa.PFA_MAGIC,
		lane_id   = 5,
		flags     = u16(rep.overall_gate),
		seed_root = F5_SEED_BASE,
		ops       = total_ops,
		mem_bytes = t4096_m3.peak_bytes,
		metric_a  = i64(t4096_m3.byte_ratio_x100),
		metric_b  = i64(t4096_m3.exact_state_pm),
		digest    = dig,
		extra     = t4096_m3.credit_mismatches,
	}
}
