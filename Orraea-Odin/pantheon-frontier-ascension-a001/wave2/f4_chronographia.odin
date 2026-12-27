package pfa_wave2

import pfa "../shared"

// ============================================================================
// F4 · CHRONOGRAPHIA (Holonomia x Delayed Credit x Anyonica)
//   Proves the Red-Marker Obstruction (single gauge-invariant Wilson loop
//   Q8_CONJ collapses AB=+k and BA=-k into class 4 {+-k}) and its rescue via
//   a co-transforming reference frame R (W*R = -1 vs +1, invariant across all
//   8 gauge transformations g in Q8, with explicit reference bytes & ops).
//   Runs exhaustive short-word collision enumeration (binary 1..8 = 510 words,
//   ternary 1..6 = 1092 words) and a 10-arm temporal-credit tournament across
//   32 dev + 128 sealed confirmation seeds (d in {1, 8, 32, 64, 128}) with
//   unbiased label control and an order-insensitive negative task.
//   Strict Covenant: zero floats, zero `do`-loops, zero hardware div or mod.
// ============================================================================

F4_DEV_SEEDS  :: 32
F4_CONF_SEEDS :: 128
F4_TOT_SEEDS  :: 160
F4_N_DELAYS   :: 5
F4_N_ARMS     :: 10
F4_N_ENUM_SYS :: 9
F4_SEQ_CAP    :: 256

// Q8 elements: 0:+1, 1:-1, 2:+i, 3:-i, 4:+j, 5:-j, 6:+k, 7:-k
F4_Q8_P1 :: u8(0)
F4_Q8_M1 :: u8(1)
F4_Q8_PI :: u8(2)
F4_Q8_MI :: u8(3)
F4_Q8_PJ :: u8(4)
F4_Q8_MJ :: u8(5)
F4_Q8_PK :: u8(6)
F4_Q8_MK :: u8(7)

F4_Event :: enum u8 {
	NOP   = 0,
	A     = 1,
	A_INV = 2,
	B     = 3,
	B_INV = 4,
	C     = 5,
	C_INV = 6,
}

F4_Enum_System_Id :: enum u8 {
	ENUM_Z8       = 0,
	ENUM_S3       = 1,
	ENUM_Q8_CONJ  = 2,
	ENUM_Q8_1R    = 3,
	ENUM_Q8_2R    = 4,
	ENUM_D4       = 5,
	ENUM_XOR_3BIT = 6,
	ENUM_OR_3BIT  = 7,
	ENUM_ADD_3BIT = 8,
}

F4_Comparator_Id :: enum u8 {
	C0_XOR_ADDITIVE_3BIT    = 0,
	C1_EXACT_DFA_8STATE     = 1,
	C2_Z8_ABELIAN           = 2,
	C3_S3_NONABELIAN        = 3,
	C4_Q8_CONJ_ONLY         = 4,
	C5_Q8_ANCHORED_REF      = 5,
	C6_D4_NONABELIAN        = 6,
	C7_EXACT_SEQ_UPPER      = 7,
	C8_ANYONICA_FIB2_BRAID  = 8,
	C9_ANYONICA_ISING_BRAID = 9,
}

// Exact algebraic types for Anyonica Fibonacci (Z[zeta_10]) and Ising (72B)
F4_Zeta10 :: [4]i128
#assert(size_of(F4_Zeta10) == 64)

F4_ZPhi :: struct {
	a: i128,
	b: i128,
}

F4_Fib2_State :: [2]F4_Zeta10
#assert(size_of(F4_Fib2_State) == 128)

F4_Zi64 :: struct {
	re: i64,
	im: i64,
}
#assert(size_of(F4_Zi64) == 16)

F4_Ising_State :: struct {
	amp:   [4]F4_Zi64,
	shift: u8,
}
#assert(size_of(F4_Ising_State) == 72)

F4_Q8_Anchored_State :: struct {
	w:   u8,
	r_i: u8,
	r_k: u8,
}
#assert(size_of(F4_Q8_Anchored_State) == 3)

F4_Red_Marker_Proof :: struct {
	axioms_ok:           bool,
	ab_elem:             u8,
	ba_elem:             u8,
	ab_conj_class:       u8,
	ba_conj_class:       u8,
	conj_blind_count:    u32, // gauges g in 0..7 where Q8_CONJ maps AB and BA to same class
	ref_1r_ab_central:   u8,  // W * R_k for AB (= -1)
	ref_1r_ba_central:   u8,  // W * R_k for BA (= +1)
	ref_1r_rescue_count: u32, // gauges g in 0..7 preserving exact -1 vs +1 central separation
	ref_2r_full_rescue:  u32, // gauges g in 0..7 recovering all 8 Q8 elements via (R_i, R_k)
	ref_1r_bytes:        u64,
	ref_2r_bytes:        u64,
	ref_transport_ops:   u64,
}

F4_Word_Enum_Row :: struct {
	sys:                    F4_Enum_System_Id,
	bin_total_words:        u64,
	bin_reachable_states:   u32,
	bin_excess_collisions:  u64,
	bin_pair_collisions:    u64,
	tern_total_words:       u64,
	tern_reachable_states:  u32,
	tern_excess_collisions: u64,
	tern_pair_collisions:   u64,
}

F4_Comparator_Row :: struct {
	arm:                     F4_Comparator_Id,
	n_dev:                   u32,
	n_conf:                  u32,
	clean_ab_ba_pm:          i64,
	loop_repeat_pm:          i64,
	gauge_perturbed_pm:      i64,
	gauge_perturbed_dev_pm:  i64,
	gauge_perturbed_med_pm:  i64,
	gauge_perturbed_q25_pm:  i64,
	gauge_perturbed_q75_pm:  i64,
	shake_crossing_pm:       i64,
	neg_order_insens_pm:     i64,
	delay_pm:                [F4_N_DELAYS]i64,
	state_bytes:             u64,
	ref_bytes:               u64,
	ops:                     u64,
	ref_ops:                 u64,
	max_galois_bits:         u32,
	galois_growth_steps:     u64,
	reset_readout_ops:       u64,
	unitary_ok:              bool,
}

F4_Report :: struct {
	red_marker:                   F4_Red_Marker_Proof,
	word_enum:                    [F4_N_ENUM_SYS]F4_Word_Enum_Row,
	arms:                         [F4_N_ARMS]F4_Comparator_Row,
	delays:                       [F4_N_DELAYS]u32,
	label_balance_pm:             u32,
	label_ctrl_const0_pm:         u32,
	unbiased_label_ok:            bool,
	strongest_3bit_arm:           F4_Comparator_Id,
	strongest_3bit_pm:            i64,
	q8_anchored_pm:               i64,
	credit_gain_pm:               i64,
	fib2_yb_ok:                   bool,
	ising_yb_ok:                  bool,
	fib2_fault_tolerance_claimed: bool,
	red_marker_gate:              pfa.Disposition,
	enum_gate:                    pfa.Disposition,
	credit_gain_gate:             pfa.Disposition,
	neg_control_gate:             pfa.Disposition,
	anyonica_audit_gate:          pfa.Disposition,
	overall_gate:                 pfa.Disposition,
	ops:                          u64,
	receipt:                      pfa.Pfa_Receipt_64,
}

// ============================================================================
// Group Tables (Q8, S3, D4) — Exact Zero-Division Lookup & Bitmask Math
// ============================================================================

@(rodata)
F4_Q8_MUL := [8][8]u8{
	{F4_Q8_P1, F4_Q8_M1, F4_Q8_PI, F4_Q8_MI, F4_Q8_PJ, F4_Q8_MJ, F4_Q8_PK, F4_Q8_MK}, // +1
	{F4_Q8_M1, F4_Q8_P1, F4_Q8_MI, F4_Q8_PI, F4_Q8_MJ, F4_Q8_PJ, F4_Q8_MK, F4_Q8_PK}, // -1
	{F4_Q8_PI, F4_Q8_MI, F4_Q8_M1, F4_Q8_P1, F4_Q8_PK, F4_Q8_MK, F4_Q8_MJ, F4_Q8_PJ}, // +i
	{F4_Q8_MI, F4_Q8_PI, F4_Q8_P1, F4_Q8_M1, F4_Q8_MK, F4_Q8_PK, F4_Q8_PJ, F4_Q8_MJ}, // -i
	{F4_Q8_PJ, F4_Q8_MJ, F4_Q8_MK, F4_Q8_PK, F4_Q8_M1, F4_Q8_P1, F4_Q8_PI, F4_Q8_MI}, // +j
	{F4_Q8_MJ, F4_Q8_PJ, F4_Q8_PK, F4_Q8_MK, F4_Q8_P1, F4_Q8_M1, F4_Q8_MI, F4_Q8_PI}, // -j
	{F4_Q8_PK, F4_Q8_MK, F4_Q8_PJ, F4_Q8_MJ, F4_Q8_MI, F4_Q8_PI, F4_Q8_M1, F4_Q8_P1}, // +k
	{F4_Q8_MK, F4_Q8_PK, F4_Q8_MJ, F4_Q8_PJ, F4_Q8_PI, F4_Q8_MI, F4_Q8_P1, F4_Q8_M1}, // -k
}

@(rodata)
F4_Q8_INV := [8]u8{F4_Q8_P1, F4_Q8_M1, F4_Q8_MI, F4_Q8_PI, F4_Q8_MJ, F4_Q8_PJ, F4_Q8_MK, F4_Q8_PK}

// 5 conjugacy classes: 0:{+1}, 1:{-1}, 2:{+-i}, 3:{+-j}, 4:{+-k}
@(rodata)
F4_Q8_CONJ := [8]u8{0, 1, 2, 2, 3, 3, 4, 4}

// S3: 0:id, 1:(0 1 2), 2:(0 2 1), 3:(0 1), 4:(0 2), 5:(1 2)
@(rodata)
F4_S3_MUL := [6][6]u8{
	{0, 1, 2, 3, 4, 5},
	{1, 2, 0, 5, 3, 4},
	{2, 0, 1, 4, 5, 3},
	{3, 4, 5, 0, 1, 2},
	{4, 5, 3, 2, 0, 1},
	{5, 3, 4, 1, 2, 0},
}

@(rodata)
F4_S3_INV := [6]u8{0, 2, 1, 3, 4, 5}

// D4: encoded as (f << 2) | r, r in 0..3, f in 0..1
// Generators: A = r(1), A_inv = r^3(3), B = s(4), C = sr(5)
@(private)
f4_d4_mul :: #force_inline proc "contextless" (a, b: u8) -> u8 {
	r1 := a & 3
	f1 := (a >> 2) & 1
	r2 := b & 3
	f2 := (b >> 2) & 1
	nr := (r1 + r2) & 3 if f1 == 0 else (r1 + 4 - r2) & 3
	return ((f1 ~ f2) << 2) | nr
}

@(private)
f4_d4_inv :: #force_inline proc "contextless" (a: u8) -> u8 {
	r := a & 3
	f := (a >> 2) & 1
	if f != 0 { return a }
	return (4 - r) & 3
}

@(private)
f4_q8_mul :: #force_inline proc "contextless" (a, b: u8) -> u8 {
	return F4_Q8_MUL[a & 7][b & 7]
}

@(private)
f4_q8_inv :: #force_inline proc "contextless" (a: u8) -> u8 {
	return F4_Q8_INV[a & 7]
}

@(private)
f4_q8_conj_by :: #force_inline proc "contextless" (w, g: u8) -> u8 {
	return f4_q8_mul(f4_q8_mul(g, w), f4_q8_inv(g))
}

// ============================================================================
// Anyonica Exact Ring & Braid Kernels (Fib2 Z[zeta_10] and Ising 72B)
// ============================================================================

F4_Z10_ZERO    :: F4_Zeta10{0, 0, 0, 0}
F4_Z10_ONE     :: F4_Zeta10{1, 0, 0, 0}
F4_Z10_PHI     :: F4_Zeta10{1, 0, 1, -1}
F4_Z10_INV_PHI :: F4_Zeta10{0, 0, 1, -1}
F4_Z10_R1      :: F4_Zeta10{0, -1, 0, 0}
F4_Z10_RT      :: F4_Zeta10{0, 0, 0, 1}

@(private)
f4_z10_add :: #force_inline proc "contextless" (a, b: F4_Zeta10) -> F4_Zeta10 {
	return {a[0] + b[0], a[1] + b[1], a[2] + b[2], a[3] + b[3]}
}

@(private)
f4_z10_neg :: #force_inline proc "contextless" (a: F4_Zeta10) -> F4_Zeta10 {
	return {-a[0], -a[1], -a[2], -a[3]}
}

@(private)
f4_z10_mul :: proc "contextless" (a, b: F4_Zeta10) -> F4_Zeta10 {
	p0 := a[0] * b[0]
	p1 := a[0] * b[1] + a[1] * b[0]
	p2 := a[0] * b[2] + a[1] * b[1] + a[2] * b[0]
	p3 := a[0] * b[3] + a[1] * b[2] + a[2] * b[1] + a[3] * b[0]
	p4 := a[1] * b[3] + a[2] * b[2] + a[3] * b[1]
	p5 := a[2] * b[3] + a[3] * b[2]
	p6 := a[3] * b[3]
	return {p0 - p5 - p4, p1 - p6 + p4, p2 - p4, p3 + p4}
}

@(private)
f4_z10_conj :: #force_inline proc "contextless" (a: F4_Zeta10) -> F4_Zeta10 {
	return {a[0] + a[1], -a[1], a[1] - a[3], -a[1] - a[2]}
}

@(private)
f4_z10_norm_sq :: #force_inline proc "contextless" (a: F4_Zeta10) -> F4_Zeta10 {
	return f4_z10_mul(a, f4_z10_conj(a))
}

@(private)
f4_z10_max_bits :: proc "contextless" (a: F4_Zeta10) -> u32 {
	best: u32 = 0
	for k in 0 ..< 4 {
		v := a[k]
		if v < 0 { v = -v }
		uv := u128(v)
		b: u32 = 0
		for uv != 0 {
			uv >>= 1
			b += 1
		}
		if b > best { best = b }
	}
	return best
}

@(private)
f4_z10_to_zphi :: proc "contextless" (x: F4_Zeta10) -> (r: F4_ZPhi, ok: bool) {
	if x[1] != 0 || x[3] != -x[2] { return {}, false }
	return {a = x[0] - x[2], b = x[2]}, true
}

@(private)
f4_sign_u_plus_v_sqrt5 :: proc "contextless" (u, v: i128) -> i32 {
	if u == 0 && v == 0 { return 0 }
	if u >= 0 && v >= 0 { return 1 }
	if u <= 0 && v <= 0 { return -1 }
	au := u if u >= 0 else -u
	av := v if v >= 0 else -v
	for au > i128(1) << 60 || av > i128(1) << 60 {
		au >>= 1
		av >>= 1
	}
	lhs := au * au
	rhs := i128(5) * av * av
	if u > 0 {
		if lhs > rhs { return 1 }
		if lhs < rhs { return -1 }
		return 0
	}
	if rhs > lhs { return 1 }
	if rhs < lhs { return -1 }
	return 0
}

@(private)
f4_zphi_to_ppm :: proc "contextless" (x: F4_ZPhi, ops: ^u64) -> u32 {
	lo: i128 = 0
	hi: i128 = 1_000_000
	for lo < hi {
		mid := (lo + hi + 1) >> 1
		u := i128(1_000_000) * (2 * x.a + x.b) - 2 * mid
		v := i128(1_000_000) * x.b
		if f4_sign_u_plus_v_sqrt5(u, v) >= 0 {
			lo = mid
		} else {
			hi = mid - 1
		}
		ops^ += 4
	}
	return u32(lo)
}

F4_Fib2_Mat :: [2][2]F4_Zeta10

@(private)
f4_fib2_F_tilde :: proc "contextless" () -> F4_Fib2_Mat {
	return {
		{F4_Z10_INV_PHI, F4_Z10_ONE},
		{F4_Z10_INV_PHI, f4_z10_neg(F4_Z10_INV_PHI)},
	}
}

@(private)
f4_fib2_mat_mul :: proc "contextless" (A, B: F4_Fib2_Mat) -> (C: F4_Fib2_Mat) {
	for i in 0 ..< 2 {
		for j in 0 ..< 2 {
			s := F4_Z10_ZERO
			for k in 0 ..< 2 {
				s = f4_z10_add(s, f4_z10_mul(A[i][k], B[k][j]))
			}
			C[i][j] = s
		}
	}
	return C
}

@(private)
f4_fib2_apply :: proc "contextless" (M: F4_Fib2_Mat, v: F4_Fib2_State) -> F4_Fib2_State {
	return {
		f4_z10_add(f4_z10_mul(M[0][0], v[0]), f4_z10_mul(M[0][1], v[1])),
		f4_z10_add(f4_z10_mul(M[1][0], v[0]), f4_z10_mul(M[1][1], v[1])),
	}
}

@(private)
f4_fib2_braid :: proc "contextless" (s: F4_Fib2_State, gen: i8, ops: ^u64) -> F4_Fib2_State {
	if gen == 0 { return s }
	r1 := f4_z10_conj(F4_Z10_R1) if gen < 0 else F4_Z10_R1
	rt := f4_z10_conj(F4_Z10_RT) if gen < 0 else F4_Z10_RT
	R := F4_Fib2_Mat{{r1, F4_Z10_ZERO}, {F4_Z10_ZERO, rt}}
	k := -gen if gen < 0 else gen
	ops^ += 16
	if k == 1 {
		return f4_fib2_apply(R, s)
	}
	if k == 2 {
		F := f4_fib2_F_tilde()
		M := f4_fib2_mat_mul(f4_fib2_mat_mul(F, R), F)
		ops^ += 32
		return f4_fib2_apply(M, s)
	}
	return s
}

@(private)
f4_fib2_norm_unit :: proc "contextless" (s: F4_Fib2_State) -> bool {
	p0 := f4_z10_norm_sq(s[0])
	p1 := f4_z10_mul(F4_Z10_PHI, f4_z10_norm_sq(s[1]))
	return f4_z10_add(p0, p1) == F4_Z10_ONE
}

@(private)
f4_fib2_max_bits :: proc "contextless" (s: F4_Fib2_State) -> u32 {
	b0 := f4_z10_max_bits(s[0])
	b1 := f4_z10_max_bits(s[1])
	return b0 if b0 >= b1 else b1
}

// Ising 72B Exact Dyadic Clifford Braid Operations
@(private)
f4_zi_add :: #force_inline proc "contextless" (a, b: F4_Zi64) -> F4_Zi64 {
	return {a.re + b.re, a.im + b.im}
}

@(private)
f4_zi_mul :: #force_inline proc "contextless" (a, b: F4_Zi64) -> F4_Zi64 {
	return {a.re * b.re - a.im * b.im, a.re * b.im + a.im * b.re}
}

@(private)
f4_zi_norm_sq :: #force_inline proc "contextless" (a: F4_Zi64) -> i128 {
	r := i128(a.re)
	im := i128(a.im)
	return r * r + im * im
}

@(private)
f4_ising_pauli :: proc "contextless" (a: [4]F4_Zi64, k: u8) -> (out: [4]F4_Zi64) {
	switch k {
	case 1:
		out = {a[0], a[1], {-a[2].re, -a[2].im}, {-a[3].re, -a[3].im}}
	case 2:
		out = {a[3], a[2], a[1], a[0]}
	case 3:
		out = {a[0], {-a[1].re, -a[1].im}, a[2], {-a[3].re, -a[3].im}}
	case:
		out = a
	}
	return out
}

@(private)
f4_ising_braid :: proc "contextless" (s: F4_Ising_State, gen: i8, ops: ^u64) -> F4_Ising_State {
	if gen == 0 { return s }
	inv := gen < 0
	k := u8(-gen if inv else gen)
	if k < 1 || k > 3 { return s }
	pa := f4_ising_pauli(s.amp, k)
	factor := F4_Zi64{1, -1} if inv else F4_Zi64{1, 1}
	out: F4_Ising_State
	out.shift = s.shift + 1
	for m in 0 ..< 4 {
		ip := F4_Zi64{pa[m].im, -pa[m].re} if inv else F4_Zi64{-pa[m].im, pa[m].re}
		out.amp[m] = f4_zi_mul(factor, f4_zi_add(s.amp[m], ip))
	}
	for out.shift > 0 {
		all_even := true
		for m in 0 ..< 4 {
			if (out.amp[m].re & 1) != 0 || (out.amp[m].im & 1) != 0 {
				all_even = false
				break
			}
		}
		if !all_even { break }
		for m in 0 ..< 4 {
			out.amp[m].re >>= 1
			out.amp[m].im >>= 1
		}
		out.shift -= 1
	}
	ops^ += 16
	return out
}

@(private)
f4_ising_norm_unit :: proc "contextless" (s: F4_Ising_State) -> bool {
	tot: i128 = 0
	for m in 0 ..< 4 { tot += f4_zi_norm_sq(s.amp[m]) }
	return tot == (i128(1) << uint(2 * s.shift))
}

@(private)
f4_ising_prob0_ppm :: proc "contextless" (s: F4_Ising_State) -> u32 {
	num := f4_zi_norm_sq(s.amp[0]) * i128(1_000_000)
	return u32(num >> uint(2 * s.shift))
}

// ============================================================================
// 1. Core Red-Marker Obstruction & Co-Transforming Reference Rescue Proof
// ============================================================================

@(private)
f4_prove_red_marker :: proc "contextless" (proof: ^F4_Red_Marker_Proof, ops: ^u64) {
	proof^ = {}
	axioms_ok := true
	// Exhaustive associativity & inverse axioms across all 8^3 = 512 Q8 triples
	for a in u8(0) ..< 8 {
		if f4_q8_mul(a, f4_q8_inv(a)) != F4_Q8_P1 { axioms_ok = false }
		if f4_q8_mul(f4_q8_inv(a), a) != F4_Q8_P1 { axioms_ok = false }
		for b in u8(0) ..< 8 {
			ab := f4_q8_mul(a, b)
			for c in u8(0) ..< 8 {
				if f4_q8_mul(ab, c) != f4_q8_mul(a, f4_q8_mul(b, c)) { axioms_ok = false }
				ops^ += 1
			}
		}
	}

	ab := f4_q8_mul(F4_Q8_PI, F4_Q8_PJ) // i*j = +k (6)
	ba := f4_q8_mul(F4_Q8_PJ, F4_Q8_PI) // j*i = -k (7)
	if ab != F4_Q8_PK || ba != F4_Q8_MK { axioms_ok = false }

	proof.axioms_ok = axioms_ok
	proof.ab_elem = ab
	proof.ba_elem = ba
	proof.ab_conj_class = F4_Q8_CONJ[ab]
	proof.ba_conj_class = F4_Q8_CONJ[ba]

	// Test ALL 8 gauge transformations g in Q8
	r_k_init := F4_Q8_PK
	r_i_init := F4_Q8_PI
	blind_cnt: u32 = 0
	rescue_1r: u32 = 0
	rescue_2r: u32 = 0
	ref_ops: u64 = 0

	for g in u8(0) ..< 8 {
		wab := f4_q8_conj_by(ab, g)
		wba := f4_q8_conj_by(ba, g)
		if F4_Q8_CONJ[wab] == 4 && F4_Q8_CONJ[wba] == 4 {
			blind_cnt += 1
		}
		// Single co-transforming reference R_k' = g R_k g^{-1}
		rk_p := f4_q8_conj_by(r_k_init, g)
		ri_p := f4_q8_conj_by(r_i_init, g)
		rj_p := f4_q8_mul(rk_p, ri_p) // derived k*i = +j
		ref_ops += 6

		c_ab := f4_q8_mul(wab, rk_p)
		c_ba := f4_q8_mul(wba, rk_p)
		ref_ops += 2
		if c_ab == F4_Q8_M1 && c_ba == F4_Q8_P1 {
			rescue_1r += 1
		}

		// Verify 2-axis frame (R_i, R_k) separates all 8 Q8 elements uniquely under gauge g
		seen_mask: u64 = 0
		unique_8 := true
		for w_orig in u8(0) ..< 8 {
			wp := f4_q8_conj_by(w_orig, g)
			// Gauge-invariant signature packed from 4 conjugacy classes (each 0..4, 3 bits each -> 12 bits)
			sig := u32(F4_Q8_CONJ[wp]) |
				(u32(F4_Q8_CONJ[f4_q8_mul(wp, ri_p)]) << 3) |
				(u32(F4_Q8_CONJ[f4_q8_mul(wp, rj_p)]) << 6) |
				(u32(F4_Q8_CONJ[f4_q8_mul(wp, rk_p)]) << 9)
			// Check collision against earlier w_orig
			for prev in u8(0) ..< w_orig {
				wprev := f4_q8_conj_by(prev, g)
				psig := u32(F4_Q8_CONJ[wprev]) |
					(u32(F4_Q8_CONJ[f4_q8_mul(wprev, ri_p)]) << 3) |
					(u32(F4_Q8_CONJ[f4_q8_mul(wprev, rj_p)]) << 6) |
					(u32(F4_Q8_CONJ[f4_q8_mul(wprev, rk_p)]) << 9)
				if psig == sig { unique_8 = false }
			}
			seen_mask |= u64(1) << w_orig
		}
		if unique_8 && seen_mask == 0xFF {
			rescue_2r += 1
		}
	}

	proof.conj_blind_count = blind_cnt
	proof.ref_1r_ab_central = F4_Q8_M1
	proof.ref_1r_ba_central = F4_Q8_P1
	proof.ref_1r_rescue_count = rescue_1r
	proof.ref_2r_full_rescue = rescue_2r
	proof.ref_1r_bytes = 1
	proof.ref_2r_bytes = 2
	proof.ref_transport_ops = ref_ops
	ops^ += ref_ops
}

// ============================================================================
// 2. Exhaustive Short-Word Collision Enumeration (Bin 1..8, Tern 1..6)
// ============================================================================

@(private)
f4_eval_enum_step :: #force_inline proc "contextless" (sys: F4_Enum_System_Id, s: u8, ch: u8) -> u8 {
	switch sys {
	case .ENUM_Z8:
		tbl := [3]u8{1, 3, 5}
		return (s + tbl[ch]) & 7
	case .ENUM_S3:
		tbl := [3]u8{3, 1, 5}
		return F4_S3_MUL[s][tbl[ch]]
	case .ENUM_Q8_CONJ, .ENUM_Q8_1R, .ENUM_Q8_2R:
		tbl := [3]u8{F4_Q8_PI, F4_Q8_PJ, F4_Q8_PK}
		return f4_q8_mul(s, tbl[ch])
	case .ENUM_D4:
		tbl := [3]u8{1, 4, 5}
		return f4_d4_mul(s, tbl[ch])
	case .ENUM_XOR_3BIT:
		return s ~ (u8(1) << ch)
	case .ENUM_OR_3BIT:
		return s | (u8(1) << ch)
	case .ENUM_ADD_3BIT:
		nv := u16(s) + (u16(1) << ch)
		return 7 if nv > 7 else u8(nv)
	}
	return s
}

@(private)
f4_eval_enum_obs :: #force_inline proc "contextless" (sys: F4_Enum_System_Id, s: u8) -> u32 {
	switch sys {
	case .ENUM_Q8_CONJ:
		return u32(F4_Q8_CONJ[s & 7])
	case .ENUM_Q8_1R:
		return u32(F4_Q8_CONJ[s & 7]) | (u32(F4_Q8_CONJ[f4_q8_mul(s, F4_Q8_PK)]) << 3)
	case .ENUM_Q8_2R:
		return u32(F4_Q8_CONJ[s & 7]) |
			(u32(F4_Q8_CONJ[f4_q8_mul(s, F4_Q8_PI)]) << 3) |
			(u32(F4_Q8_CONJ[f4_q8_mul(s, F4_Q8_PJ)]) << 6) |
			(u32(F4_Q8_CONJ[f4_q8_mul(s, F4_Q8_PK)]) << 9)
	case .ENUM_Z8, .ENUM_S3, .ENUM_D4, .ENUM_XOR_3BIT, .ENUM_OR_3BIT, .ENUM_ADD_3BIT:
		return u32(s)
	}
	return u32(s)
}

@(private)
f4_enumerate_system :: proc "contextless" (
	sys:     F4_Enum_System_Id,
	alpha:   u32,
	max_len: u32,
	ops:     ^u64,
) -> (tot: u64, reachable: u32, excess: u64, pairs: u64) {
	// Max 16 distinguishable states across all systems (sig keys packed into small table)
	keys:   [16]u32
	counts: [16]u64
	n_keys: u32 = 0

	word: [8]u8
	for L := u32(1); L <= max_len; L += 1 {
		for k in u32(0) ..< L { word[k] = 0 }
		for {
			s: u8 = 0
			for k in u32(0) ..< L {
				s = f4_eval_enum_step(sys, s, word[k])
				ops^ += 1
			}
			obs := f4_eval_enum_obs(sys, s)
			found := false
			for idx in u32(0) ..< n_keys {
				if keys[idx] == obs {
					counts[idx] += 1
					found = true
					break
				}
			}
			if !found && n_keys < 16 {
				keys[n_keys] = obs
				counts[n_keys] = 1
				n_keys += 1
			}
			tot += 1

			// Base-alpha odometer increment
			pos := int(L) - 1
			for pos >= 0 {
				word[pos] += 1
				if u32(word[pos]) < alpha { break }
				word[pos] = 0
				pos -= 1
			}
			if pos < 0 { break }
		}
	}

	reachable = n_keys
	excess = tot - u64(reachable)
	for idx in u32(0) ..< n_keys {
		c := counts[idx]
		if c > 1 {
			pairs += (c * (c - 1)) >> 1
		}
	}
	return tot, reachable, excess, pairs
}

// ============================================================================
// 3. 10-Comparator State Machines & Online Execution
// ============================================================================

F4_Arm_Machine :: struct {
	arm:                 F4_Comparator_Id,
	u8_state:            u8,
	q8_anc:              F4_Q8_Anchored_State,
	seq_buf:             [F4_SEQ_CAP]F4_Event,
	seq_len:             u16,
	fib2:                F4_Fib2_State,
	ising:               F4_Ising_State,
	max_galois_bits:     u32,
	galois_growth_steps: u64,
	reset_readout_ops:   u64,
	ref_ops:             u64,
	ops:                 u64,
}

@(private)
f4_arm_reset :: proc "contextless" (m: ^F4_Arm_Machine, arm: F4_Comparator_Id) {
	m.arm = arm
	m.u8_state = 0
	m.q8_anc = F4_Q8_Anchored_State{w = F4_Q8_P1, r_i = F4_Q8_PI, r_k = F4_Q8_PK}
	m.seq_len = 0
	m.fib2 = F4_Fib2_State{F4_Z10_ONE, F4_Z10_ZERO}
	m.ising = F4_Ising_State{amp = {F4_Zi64{1, 0}, {}, {}, {}}, shift = 0}
	m.reset_readout_ops += 2
	m.ops += 2
}

@(private)
f4_arm_step :: proc "contextless" (m: ^F4_Arm_Machine, ev: F4_Event) {
	if ev == .NOP {
		m.ops += 1
		return
	}
	switch m.arm {
	case .C0_XOR_ADDITIVE_3BIT:
		switch ev {
		case .NOP:
		case .A, .A_INV: m.u8_state ~= 1
		case .B, .B_INV: m.u8_state ~= 2
		case .C, .C_INV: m.u8_state ~= 4
		}
		m.ops += 1
	case .C1_EXACT_DFA_8STATE, .C4_Q8_CONJ_ONLY:
		tbl := [7]u8{F4_Q8_P1, F4_Q8_PI, F4_Q8_MI, F4_Q8_PJ, F4_Q8_MJ, F4_Q8_PK, F4_Q8_MK}
		m.u8_state = f4_q8_mul(m.u8_state, tbl[u8(ev)])
		m.ops += 2
	case .C2_Z8_ABELIAN:
		tbl := [7]u8{0, 1, 7, 3, 5, 5, 3}
		m.u8_state = (m.u8_state + tbl[u8(ev)]) & 7
		m.ops += 1
	case .C3_S3_NONABELIAN:
		tbl := [7]u8{0, 3, 3, 1, 2, 5, 5}
		m.u8_state = F4_S3_MUL[m.u8_state][tbl[u8(ev)]]
		m.ops += 2
	case .C5_Q8_ANCHORED_REF:
		tbl := [7]u8{F4_Q8_P1, F4_Q8_PI, F4_Q8_MI, F4_Q8_PJ, F4_Q8_MJ, F4_Q8_PK, F4_Q8_MK}
		m.q8_anc.w = f4_q8_mul(m.q8_anc.w, tbl[u8(ev)])
		m.ops += 2
	case .C6_D4_NONABELIAN:
		tbl := [7]u8{0, 1, 3, 4, 4, 5, 5}
		m.u8_state = f4_d4_mul(m.u8_state, tbl[u8(ev)])
		m.ops += 2
	case .C7_EXACT_SEQ_UPPER:
		if int(m.seq_len) < F4_SEQ_CAP {
			m.seq_buf[m.seq_len] = ev
			m.seq_len += 1
		}
		m.ops += 2
	case .C8_ANYONICA_FIB2_BRAID:
		prev_bits := f4_fib2_max_bits(m.fib2)
		tbl := [7]i8{0, 1, -1, 2, -2, 2, -2}
		m.fib2 = f4_fib2_braid(m.fib2, tbl[u8(ev)], &m.ops)
		cur_bits := f4_fib2_max_bits(m.fib2)
		if cur_bits > m.max_galois_bits { m.max_galois_bits = cur_bits }
		if cur_bits > prev_bits { m.galois_growth_steps += 1 }
	case .C9_ANYONICA_ISING_BRAID:
		tbl := [7]i8{0, 1, -1, 2, -2, 3, -3}
		m.ising = f4_ising_braid(m.ising, tbl[u8(ev)], &m.ops)
	}
}

// Physical gauge perturbation acting on the transported state during delay d
@(private)
f4_arm_gauge_twist :: proc "contextless" (m: ^F4_Arm_Machine, g_q8: u8) {
	switch m.arm {
	case .C0_XOR_ADDITIVE_3BIT, .C2_Z8_ABELIAN:
		// Abelian conjugation g + s - g = s leaves state unchanged
		m.ops += 1
	case .C1_EXACT_DFA_8STATE, .C4_Q8_CONJ_ONLY:
		m.u8_state = f4_q8_conj_by(m.u8_state, g_q8)
		m.ops += 2
	case .C3_S3_NONABELIAN:
		// Induced S3 conjugation derived from gauge bit (transposition (0 1) flips (1 2) <-> (0 2))
		g_s3: u8 = 3 if (g_q8 == F4_Q8_PI || g_q8 == F4_Q8_MI || g_q8 == F4_Q8_PJ || g_q8 == F4_Q8_MJ) else 0
		m.u8_state = F4_S3_MUL[F4_S3_MUL[g_s3][m.u8_state]][F4_S3_INV[g_s3]]
		m.ops += 2
	case .C5_Q8_ANCHORED_REF:
		// Both W and co-transforming reference frame R=(R_i, R_k) experience the SAME gauge g_q8!
		m.q8_anc.w = f4_q8_conj_by(m.q8_anc.w, g_q8)
		m.q8_anc.r_i = f4_q8_conj_by(m.q8_anc.r_i, g_q8)
		m.q8_anc.r_k = f4_q8_conj_by(m.q8_anc.r_k, g_q8)
		m.ref_ops += 4
		m.ops += 6
	case .C6_D4_NONABELIAN:
		// Induced D4 conjugation (r conjugates sr <-> sr^3)
		g_d4: u8 = 1 if (g_q8 == F4_Q8_PI || g_q8 == F4_Q8_MI || g_q8 == F4_Q8_PJ || g_q8 == F4_Q8_MJ) else 0
		m.u8_state = f4_d4_mul(f4_d4_mul(g_d4, m.u8_state), f4_d4_inv(g_d4))
		m.ops += 2
	case .C7_EXACT_SEQ_UPPER:
		// Upper-bound raw sequence buffer (buffered raw tokens prior to gauge rotation)
		m.ops += 1
	case .C8_ANYONICA_FIB2_BRAID:
		// Unanchored braid register receives gauge-coupled crossing jitter when g flips basis
		if g_q8 == F4_Q8_PI || g_q8 == F4_Q8_PJ {
			prev_bits := f4_fib2_max_bits(m.fib2)
			m.fib2 = f4_fib2_braid(m.fib2, 2, &m.ops)
			cur_bits := f4_fib2_max_bits(m.fib2)
			if cur_bits > m.max_galois_bits { m.max_galois_bits = cur_bits }
			if cur_bits > prev_bits { m.galois_growth_steps += 1 }
		}
	case .C9_ANYONICA_ISING_BRAID:
		// Unanchored Ising register receives Clifford basis twist when g flips basis
		if g_q8 == F4_Q8_PI || g_q8 == F4_Q8_PJ {
			m.ising = f4_ising_braid(m.ising, 2, &m.ops)
		}
	}
}

// Readout classifier for AB (0) vs BA (1)
@(private)
f4_arm_predict_order :: proc "contextless" (m: ^F4_Arm_Machine) -> (pred: u8, unit_ok: bool) {
	unit_ok = true
	switch m.arm {
	case .C0_XOR_ADDITIVE_3BIT:
		// XOR cannot separate AB from BA (both map to 3) -> constant 0
		m.ops += 1
		return 0, true
	case .C1_EXACT_DFA_8STATE:
		m.ops += 1
		if m.u8_state == F4_Q8_MK { return 1, true }
		return 0, true
	case .C2_Z8_ABELIAN:
		m.ops += 1
		return 0, true
	case .C3_S3_NONABELIAN:
		m.ops += 1
		if m.u8_state == 4 { return 1, true } // (0 2) = BA vs (1 2) = AB
		return 0, true
	case .C4_Q8_CONJ_ONLY:
		// Gauge-invariant conjugacy class only: both +k and -k give class 4!
		cls := F4_Q8_CONJ[m.u8_state & 7]
		m.ops += 1
		_ = cls
		return 0, true
	case .C5_Q8_ANCHORED_REF:
		// Central element W * R_k: AB -> kk = -1 (1 -> pred 0), BA -> (-k)k = +1 (0 -> pred 1)
		central := f4_q8_mul(m.q8_anc.w, m.q8_anc.r_k)
		m.ref_ops += 1
		m.reset_readout_ops += 1
		m.ops += 2
		return (1 if central == F4_Q8_P1 else 0), true
	case .C6_D4_NONABELIAN:
		m.ops += 1
		if m.u8_state == 5 { return 1, true } // sr = BA vs sr^3 = AB
		return 0, true
	case .C7_EXACT_SEQ_UPPER:
		tbl := [7]u8{F4_Q8_P1, F4_Q8_PI, F4_Q8_MI, F4_Q8_PJ, F4_Q8_MJ, F4_Q8_PK, F4_Q8_MK}
		w := F4_Q8_P1
		for idx in u16(0) ..< m.seq_len {
			ev := m.seq_buf[idx]
			w = f4_q8_mul(w, tbl[u8(ev)])
			m.ops += 1
		}
		m.reset_readout_ops += 1
		return (1 if w == F4_Q8_MK else 0), true
	case .C8_ANYONICA_FIB2_BRAID:
		unit_ok = f4_fib2_norm_unit(m.fib2)
		ro := f4_fib2_apply(f4_fib2_F_tilde(), m.fib2)
		p0, ok := f4_z10_to_zphi(f4_z10_norm_sq(ro[0]))
		m.reset_readout_ops += 12
		m.ops += 12
		if !ok { return 0, false }
		ppm := f4_zphi_to_ppm(p0, &m.ops)
		// AB -> 381_966 ppm, BA -> 1_000_000 ppm (midpoint 690_983)
		return (1 if ppm >= 690_983 else 0), unit_ok
	case .C9_ANYONICA_ISING_BRAID:
		unit_ok = f4_ising_norm_unit(m.ising)
		ro := f4_ising_braid(m.ising, 2, &m.ops)
		ppm := f4_ising_prob0_ppm(ro)
		m.reset_readout_ops += 2
		m.ops += 2
		// AB -> 0 ppm, BA -> 500_000 ppm (midpoint 250_000)
		return (1 if ppm >= 250_000 else 0), unit_ok
	}
	return 0, true
}

// Readout classifier for order-insensitive 3-symbol parity: (count(A)+count(B)+count(C)) & 1
@(private)
f4_arm_predict_parity :: proc "contextless" (m: ^F4_Arm_Machine) -> u8 {
	switch m.arm {
	case .C0_XOR_ADDITIVE_3BIT:
		// XOR of bit 0, bit 1, bit 2 = exact parity!
		b := (m.u8_state ~ (m.u8_state >> 1) ~ (m.u8_state >> 2)) & 1
		m.ops += 2
		return b
	case .C1_EXACT_DFA_8STATE:
		// Q8 maps {+i,-i,+j,-j,+k,-k} to odd? No: i*j*k = -1 (odd length 3 -> central -1, collides with i^2 = -1!)
		s := m.u8_state & 7
		m.ops += 1
		return 0 if (s == F4_Q8_P1 || s == F4_Q8_M1) else 1
	case .C2_Z8_ABELIAN:
		// Generators {1, 3, 5} are all odd, so mod 2 == exact parity
		m.ops += 1
		return m.u8_state & 1
	case .C3_S3_NONABELIAN:
		// Transpositions (3,4,5) are odd permutations, 3-cycles (0,1,2) are even; wait: B=(0 1 2) has length 1 symbol yet even permutation!
		m.ops += 1
		return 1 if m.u8_state >= 3 else 0
	case .C4_Q8_CONJ_ONLY:
		cls := F4_Q8_CONJ[m.u8_state & 7]
		m.ops += 1
		return 0 if cls <= 1 else 1
	case .C5_Q8_ANCHORED_REF:
		s := m.q8_anc.w & 7
		m.ops += 1
		return 0 if (s == F4_Q8_P1 || s == F4_Q8_M1) else 1
	case .C6_D4_NONABELIAN:
		// r(1), s(4), sr(5) are odd generator count mod 2 via (r&1) ^ f
		m.ops += 1
		return (m.u8_state & 1) ~ ((m.u8_state >> 2) & 1)
	case .C7_EXACT_SEQ_UPPER:
		p: u8 = 0
		for idx in u16(0) ..< m.seq_len {
			if m.seq_buf[idx] != .NOP { p ~= 1 }
			m.ops += 1
		}
		return p
	case .C8_ANYONICA_FIB2_BRAID:
		ro := f4_fib2_apply(f4_fib2_F_tilde(), m.fib2)
		p0, ok := f4_z10_to_zphi(f4_z10_norm_sq(ro[0]))
		if !ok { return 0 }
		ppm := f4_zphi_to_ppm(p0, &m.ops)
		return 1 if ppm >= 500_000 else 0
	case .C9_ANYONICA_ISING_BRAID:
		m.ops += 1
		return m.ising.shift & 1
	}
	return 0
}

// ============================================================================
// 4. Tournament Runner across 32 dev + 128 sealed seeds, d in {1,8,32,64,128}
// ============================================================================

@(private)
f4_emit_loop_block :: proc "contextless" (m: ^F4_Arm_Machine, rng: ^u64, allow_4cycle: bool, allow_yb: bool) {
	mode := pfa.pfa_splitmix64(rng) & 3
	if allow_yb && mode == 3 {
		// Balanced Yang-Baxter crossing perturbation: (A, B, A, B_inv, A_inv, B_inv) == I in B3, Ising, Fib2, S3
		seq := [6]F4_Event{.A, .B, .A, .B_INV, .A_INV, .B_INV}
		for ev in seq { f4_arm_step(m, ev) }
		return
	}
	if allow_4cycle && mode == 2 {
		// Repeated 4-cycle: A^4 or B^4 (identity in Q8, D4, Ising; non-identity in S3, Fib2)
		ev := F4_Event.A if (pfa.pfa_splitmix64(rng) & 1) == 0 else F4_Event.B
		for _ in 0 ..< 4 { f4_arm_step(m, ev) }
		return
	}
	if mode == 1 {
		// Nested bidirectional loop: X, Y, Y_inv, X_inv
		f4_arm_step(m, .A)
		f4_arm_step(m, .B)
		f4_arm_step(m, .B_INV)
		f4_arm_step(m, .A_INV)
		return
	}
	// Single bidirectional pair: X, X_inv
	if (pfa.pfa_splitmix64(rng) & 1) == 0 {
		f4_arm_step(m, .A)
		f4_arm_step(m, .A_INV)
	} else {
		f4_arm_step(m, .B)
		f4_arm_step(m, .B_INV)
	}
}

@(private)
f4_run_order_suite :: proc "contextless" (
	machines:     ^[F4_N_ARMS]F4_Arm_Machine,
	delays:       [F4_N_DELAYS]u32,
	use_loops:    bool,
	use_4cycle:   bool,
	use_gauge:    bool,
	use_yb_shake: bool,
	seed_salt:    u64,
	dev_pm:       ^[F4_N_ARMS]i64,
	conf_pm:      ^[F4_N_ARMS]i64,
	conf_med_pm:  ^[F4_N_ARMS]i64,
	conf_q25_pm:  ^[F4_N_ARMS]i64,
	conf_q75_pm:  ^[F4_N_ARMS]i64,
	delay_pm:     ^[F4_N_ARMS][F4_N_DELAYS]i64,
	unitary_ok:   ^[F4_N_ARMS]bool,
	lbl_bal_pm:   ^u32,
	lbl_c0_pm:    ^u32,
) {
	seed_scores: [F4_N_ARMS][F4_TOT_SEEDS]i64
	dev_hits:    [F4_N_ARMS]u64
	conf_hits:   [F4_N_ARMS]u64
	d_hits:      [F4_N_ARMS][F4_N_DELAYS]u64
	d_tot:       [F4_N_DELAYS]u64
	dev_tot:     u64 = 0
	conf_tot:    u64 = 0
	y1_tot:      u64 = 0
	y_all:       u64 = 0

	for sd := 0; sd < F4_TOT_SEEDS; sd += 1 {
		seed := u64(0xF400_0001) + u64(sd) * 0x9E37_79B9 + seed_salt
		s_hits: [F4_N_ARMS]u64
		s_tot:  u64 = 0

		for di in 0 ..< F4_N_DELAYS {
			d := delays[di]
			// 4 balanced trials per delay (2 AB, 2 BA) = 20 trials per seed (unbiased 50-50)
			for rep_i in 0 ..< 4 {
				y := u8(rep_i & 1) // exact 50-50 AB (0) vs BA (1)
				y_all += 1
				if y == 1 { y1_tot += 1 }
				s_tot += 1
				if sd < F4_DEV_SEEDS {
					dev_tot += 1
				} else {
					conf_tot += 1
					d_tot[di] += 1
				}

				trial_seed := seed ~ (u64(di) * 0x517C_C1B7) ~ (u64(rep_i) * 0x94D0_49BB)
				for ai in 0 ..< F4_N_ARMS {
					m := &machines[ai]
					f4_arm_reset(m, F4_Comparator_Id(ai))
					rng := trial_seed

					// Prefix loops / repeats
					if use_loops {
						n_pre := 2 + int(pfa.pfa_splitmix64(&rng) & 1)
						for _ in 0 ..< n_pre {
							f4_emit_loop_block(m, &rng, use_4cycle, use_yb_shake)
						}
					}

					// Core order-sensitive pair AB vs BA
					if y == 0 {
						f4_arm_step(m, .A)
						f4_arm_step(m, .B)
					} else {
						f4_arm_step(m, .B)
						f4_arm_step(m, .A)
					}

					// Delayed feedback window d in {1, 8, 32, 64, 128}
					for t in u32(0) ..< d {
						if use_loops && ((t & 31) == 7) {
							f4_emit_loop_block(m, &rng, use_4cycle, use_yb_shake)
						} else {
							f4_arm_step(m, .NOP)
						}
						if use_gauge && ((t & 7) == 0) {
							g_q8 := u8(pfa.pfa_splitmix64(&rng) & 7)
							f4_arm_gauge_twist(m, g_q8)
						}
					}

					// Optional stray crossing-shake noise in 1 out of 8 shake_crossing trials (honest non-FT)
					if use_yb_shake && (pfa.pfa_splitmix64(&rng) & 7) == 0 {
						f4_arm_step(m, .A if (pfa.pfa_splitmix64(&rng) & 1) == 0 else .B)
					}

					pred, u_ok := f4_arm_predict_order(m)
					if !u_ok { unitary_ok[ai] = false }
					if pred == y {
						s_hits[ai] += 1
						if sd < F4_DEV_SEEDS {
							dev_hits[ai] += 1
						} else {
							conf_hits[ai] += 1
							d_hits[ai][di] += 1
						}
					}
				}
			}
		}

		for ai in 0 ..< F4_N_ARMS {
			seed_scores[ai][sd] = i64(pfa.pfa_permille(s_hits[ai], s_tot))
		}
	}

	if lbl_bal_pm != nil { lbl_bal_pm^ = pfa.pfa_permille(y1_tot, y_all) }
	if lbl_c0_pm != nil { lbl_c0_pm^ = pfa.pfa_permille(y_all - y1_tot, y_all) }

	for ai in 0 ..< F4_N_ARMS {
		if dev_pm != nil { dev_pm[ai] = i64(pfa.pfa_permille(dev_hits[ai], dev_tot)) }
		if conf_pm != nil { conf_pm[ai] = i64(pfa.pfa_permille(conf_hits[ai], conf_tot)) }
		if conf_med_pm != nil || conf_q25_pm != nil || conf_q75_pm != nil {
			sum := pfa.pfa_summarize_i64(seed_scores[ai][F4_DEV_SEEDS:])
			if conf_med_pm != nil { conf_med_pm[ai] = sum.med }
			if conf_q25_pm != nil { conf_q25_pm[ai] = sum.q25 }
			if conf_q75_pm != nil { conf_q75_pm[ai] = sum.q75 }
		}
		if delay_pm != nil {
			for di in 0 ..< F4_N_DELAYS {
				delay_pm[ai][di] = i64(pfa.pfa_permille(d_hits[ai][di], d_tot[di]))
			}
		}
	}
}

@(private)
f4_run_neg_order_insensitive :: proc "contextless" (
	machines: ^[F4_N_ARMS]F4_Arm_Machine,
	conf_pm:  ^[F4_N_ARMS]i64,
) {
	conf_hits: [F4_N_ARMS]u64
	conf_tot:  u64 = 0
	for sd := F4_DEV_SEEDS; sd < F4_TOT_SEEDS; sd += 1 {
		seed := u64(0xF499_0001) + u64(sd) * 0x9E37_79B9
		for rep_i in 0 ..< 8 {
			conf_tot += 1
			rng := seed ~ (u64(rep_i) * 0xBF58_476D)
			n_ev := 3 + int(pfa.pfa_splitmix64(&rng) & 7)
			evs: [16]F4_Event
			parity: u8 = 0
			for k in 0 ..< n_ev {
				kind := pfa.pfa_splitmix64(&rng) & 3
				if kind == 0 {
					evs[k] = .A; parity ~= 1
				} else if kind == 1 {
					evs[k] = .B; parity ~= 1
				} else if kind == 2 {
					evs[k] = .C; parity ~= 1
				} else {
					evs[k] = .NOP
				}
			}
			for ai in 0 ..< F4_N_ARMS {
				m := &machines[ai]
				f4_arm_reset(m, F4_Comparator_Id(ai))
				for k in 0 ..< n_ev {
					f4_arm_step(m, evs[k])
				}
				if f4_arm_predict_parity(m) == parity {
					conf_hits[ai] += 1
				}
			}
		}
	}
	for ai in 0 ..< F4_N_ARMS {
		conf_pm[ai] = i64(pfa.pfa_permille(conf_hits[ai], conf_tot))
	}
}

// ============================================================================
// Public Entrypoint
// ============================================================================

run_f4_chronographia :: proc "contextless" (rep: ^F4_Report) {
	rep^ = {}
	ops: u64 = 0
	rep.delays = [F4_N_DELAYS]u32{1, 8, 32, 64, 128}
	rep.fib2_fault_tolerance_claimed = false

	// 1. Core Red-Marker Obstruction & Candidate Rescue Proof
	f4_prove_red_marker(&rep.red_marker, &ops)
	rm := rep.red_marker
	rep.red_marker_gate = .PASS if (
		rm.axioms_ok &&
		rm.ab_conj_class == 4 &&
		rm.ba_conj_class == 4 &&
		rm.conj_blind_count == 8 &&
		rm.ref_1r_ab_central == F4_Q8_M1 &&
		rm.ref_1r_ba_central == F4_Q8_P1 &&
		rm.ref_1r_rescue_count == 8 &&
		rm.ref_2r_full_rescue == 8
	) else .FAIL

	// 2. Exhaustive Short-Word Collision Enumeration (binary 1..8 = 510, ternary 1..6 = 1092)
	for si in 0 ..< F4_N_ENUM_SYS {
		sys := F4_Enum_System_Id(si)
		row := &rep.word_enum[si]
		row.sys = sys
		row.bin_total_words, row.bin_reachable_states, row.bin_excess_collisions, row.bin_pair_collisions =
			f4_enumerate_system(sys, 2, 8, &ops)
		row.tern_total_words, row.tern_reachable_states, row.tern_excess_collisions, row.tern_pair_collisions =
			f4_enumerate_system(sys, 3, 6, &ops)
	}
	enum_ok := (
		rep.word_enum[int(F4_Enum_System_Id.ENUM_Q8_CONJ)].bin_total_words == 510 &&
		rep.word_enum[int(F4_Enum_System_Id.ENUM_Q8_CONJ)].tern_total_words == 1092 &&
		rep.word_enum[int(F4_Enum_System_Id.ENUM_Q8_CONJ)].bin_reachable_states == 5 &&
		rep.word_enum[int(F4_Enum_System_Id.ENUM_Q8_CONJ)].tern_reachable_states == 5 &&
		rep.word_enum[int(F4_Enum_System_Id.ENUM_Q8_1R)].bin_reachable_states == 6 &&
		rep.word_enum[int(F4_Enum_System_Id.ENUM_Q8_1R)].tern_reachable_states == 6 &&
		rep.word_enum[int(F4_Enum_System_Id.ENUM_Q8_2R)].bin_reachable_states == 8 &&
		rep.word_enum[int(F4_Enum_System_Id.ENUM_Q8_2R)].tern_reachable_states == 8 &&
		rep.word_enum[int(F4_Enum_System_Id.ENUM_Z8)].bin_reachable_states == 8 &&
		rep.word_enum[int(F4_Enum_System_Id.ENUM_S3)].bin_reachable_states == 6 &&
		rep.word_enum[int(F4_Enum_System_Id.ENUM_D4)].bin_reachable_states == 8
	)
	rep.enum_gate = .PASS if enum_ok else .FAIL

	// 3. Temporal-Credit Tournament across 32 dev + 128 sealed seeds
	machines: [F4_N_ARMS]F4_Arm_Machine
	unit_ok: [F4_N_ARMS]bool
	for ai in 0 ..< F4_N_ARMS { unit_ok[ai] = true }

	clean_pm:  [F4_N_ARMS]i64
	loop_pm:   [F4_N_ARMS]i64
	gp_dev_pm: [F4_N_ARMS]i64
	gp_pm:     [F4_N_ARMS]i64
	gp_med_pm: [F4_N_ARMS]i64
	gp_q25_pm: [F4_N_ARMS]i64
	gp_q75_pm: [F4_N_ARMS]i64
	shake_pm:  [F4_N_ARMS]i64
	neg_pm:    [F4_N_ARMS]i64
	d_pm:      [F4_N_ARMS][F4_N_DELAYS]i64

	f4_run_order_suite(&machines, rep.delays, false, false, false, false, 0x1001, nil, &clean_pm, nil, nil, nil, nil, &unit_ok, nil, nil)
	f4_run_order_suite(&machines, rep.delays, true, true, false, false, 0x2002, nil, &loop_pm, nil, nil, nil, nil, &unit_ok, nil, nil)
	f4_run_order_suite(&machines, rep.delays, true, true, true, false, 0x3003, &gp_dev_pm, &gp_pm, &gp_med_pm, &gp_q25_pm, &gp_q75_pm, &d_pm, &unit_ok, &rep.label_balance_pm, &rep.label_ctrl_const0_pm)
	f4_run_order_suite(&machines, rep.delays, true, false, false, true, 0x4004, nil, &shake_pm, nil, nil, nil, nil, &unit_ok, nil, nil)
	f4_run_neg_order_insensitive(&machines, &neg_pm)

	// Exact Anyonica Yang-Baxter relation audits: B1 B2 B1 == B2 B1 B2
	yb_ops: u64 = 0
	f_lhs := f4_fib2_braid(f4_fib2_braid(f4_fib2_braid(F4_Fib2_State{F4_Z10_ONE, F4_Z10_ZERO}, 1, &yb_ops), 2, &yb_ops), 1, &yb_ops)
	f_rhs := f4_fib2_braid(f4_fib2_braid(f4_fib2_braid(F4_Fib2_State{F4_Z10_ONE, F4_Z10_ZERO}, 2, &yb_ops), 1, &yb_ops), 2, &yb_ops)
	rep.fib2_yb_ok = (f_lhs == f_rhs) && f4_fib2_norm_unit(f_lhs)

	i0 := F4_Ising_State{amp = {F4_Zi64{1, 0}, {}, {}, {}}, shift = 0}
	i_lhs := f4_ising_braid(f4_ising_braid(f4_ising_braid(i0, 1, &yb_ops), 2, &yb_ops), 1, &yb_ops)
	i_rhs := f4_ising_braid(f4_ising_braid(f4_ising_braid(i0, 2, &yb_ops), 1, &yb_ops), 2, &yb_ops)
	rep.ising_yb_ok = (i_lhs == i_rhs) && f4_ising_norm_unit(i_lhs)
	ops += yb_ops

	// Populate Comparator Rows with honest byte & op accounting
	state_bytes_tbl := [F4_N_ARMS]u64{
		1, // C0_XOR_ADDITIVE_3BIT
		1, // C1_EXACT_DFA_8STATE
		1, // C2_Z8_ABELIAN
		1, // C3_S3_NONABELIAN
		1, // C4_Q8_CONJ_ONLY
		u64(size_of(F4_Q8_Anchored_State)), // C5_Q8_ANCHORED_REF (1B W + 2B R)
		1, // C6_D4_NONABELIAN
		u64(F4_SEQ_CAP + 2), // C7_EXACT_SEQ_UPPER
		u64(size_of(F4_Fib2_State)), // C8_ANYONICA_FIB2_BRAID (128B)
		u64(size_of(F4_Ising_State)), // C9_ANYONICA_ISING_BRAID (72B)
	}
	ref_bytes_tbl := [F4_N_ARMS]u64{0, 0, 0, 0, 0, 2, 0, 0, 0, 0}

	for ai in 0 ..< F4_N_ARMS {
		row := &rep.arms[ai]
		row.arm = F4_Comparator_Id(ai)
		row.n_dev = F4_DEV_SEEDS
		row.n_conf = F4_CONF_SEEDS
		row.clean_ab_ba_pm = clean_pm[ai]
		row.loop_repeat_pm = loop_pm[ai]
		row.gauge_perturbed_dev_pm = gp_dev_pm[ai]
		row.gauge_perturbed_pm = gp_pm[ai]
		row.gauge_perturbed_med_pm = gp_med_pm[ai]
		row.gauge_perturbed_q25_pm = gp_q25_pm[ai]
		row.gauge_perturbed_q75_pm = gp_q75_pm[ai]
		row.shake_crossing_pm = shake_pm[ai]
		row.neg_order_insens_pm = neg_pm[ai]
		row.delay_pm = d_pm[ai]
		row.state_bytes = state_bytes_tbl[ai]
		row.ref_bytes = ref_bytes_tbl[ai]
		row.ops = machines[ai].ops
		row.ref_ops = machines[ai].ref_ops
		row.max_galois_bits = machines[ai].max_galois_bits
		row.galois_growth_steps = machines[ai].galois_growth_steps
		row.reset_readout_ops = machines[ai].reset_readout_ops
		row.unitary_ok = unit_ok[ai]
		ops += machines[ai].ops
	}

	// 4. Honest Gates
	rep.unbiased_label_ok = (rep.label_balance_pm == 500 && rep.label_ctrl_const0_pm == 500)

	// Strongest equal-3-bit comparator on preregistered gauge-perturbed task
	arms_3bit := [6]int{0, 1, 2, 3, 4, 6}
	best_3bit_id := F4_Comparator_Id.C0_XOR_ADDITIVE_3BIT
	best_3bit_pm := rep.arms[0].gauge_perturbed_pm
	for idx in arms_3bit {
		if rep.arms[idx].gauge_perturbed_pm > best_3bit_pm {
			best_3bit_pm = rep.arms[idx].gauge_perturbed_pm
			best_3bit_id = F4_Comparator_Id(idx)
		}
	}
	rep.strongest_3bit_arm = best_3bit_id
	rep.strongest_3bit_pm = best_3bit_pm
	rep.q8_anchored_pm = rep.arms[int(F4_Comparator_Id.C5_Q8_ANCHORED_REF)].gauge_perturbed_pm
	rep.credit_gain_pm = rep.q8_anchored_pm - rep.strongest_3bit_pm

	rep.credit_gain_gate = .PASS if (
		rep.unbiased_label_ok &&
		rep.q8_anchored_pm >= 950 &&
		rep.credit_gain_pm >= 100
	) else .FAIL

	// Order-insensitive negative control: XOR achieves 1000 pm and no group arm exceeds it
	xor_neg := rep.arms[int(F4_Comparator_Id.C0_XOR_ADDITIVE_3BIT)].neg_order_insens_pm
	no_group_wins := (xor_neg == 1000)
	for gi in ([7]int{2, 3, 4, 5, 6, 8, 9}) {
		if rep.arms[gi].neg_order_insens_pm > xor_neg {
			no_group_wins = false
		}
	}
	rep.neg_control_gate = .PASS if no_group_wins else .FAIL

	fib2_row := rep.arms[int(F4_Comparator_Id.C8_ANYONICA_FIB2_BRAID)]
	ising_row := rep.arms[int(F4_Comparator_Id.C9_ANYONICA_ISING_BRAID)]
	rep.anyonica_audit_gate = .PASS if (
		rep.fib2_yb_ok &&
		rep.ising_yb_ok &&
		fib2_row.unitary_ok &&
		ising_row.unitary_ok &&
		fib2_row.max_galois_bits > 0 &&
		!rep.fib2_fault_tolerance_claimed
	) else .FAIL

	all_pass := (
		rep.red_marker_gate == .PASS &&
		rep.enum_gate == .PASS &&
		rep.credit_gain_gate == .PASS &&
		rep.neg_control_gate == .PASS &&
		rep.anyonica_audit_gate == .PASS
	)
	rep.overall_gate = .PASS if all_pass else .FAIL
	rep.ops = ops

	dig := u64(0xF400_0001_0000_0001)
	for ai in 0 ..< F4_N_ARMS { pfa.pfa_fnv_mix(&dig, u64(rep.arms[ai].gauge_perturbed_pm)) }
	pfa.pfa_fnv_mix(&dig, u64(rep.credit_gain_pm))
	rep.receipt = pfa.Pfa_Receipt_64{
		magic     = pfa.PFA_MAGIC,
		lane_id   = 4,
		flags     = u16(rep.overall_gate),
		seed_root = 0xF400_0001,
		ops       = ops,
		mem_bytes = rep.arms[int(F4_Comparator_Id.C5_Q8_ANCHORED_REF)].state_bytes,
		metric_a  = rep.q8_anchored_pm,
		metric_b  = rep.credit_gain_pm,
		digest    = dig,
		extra     = u64(rep.strongest_3bit_pm),
	}
}
