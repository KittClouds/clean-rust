package elitzur_a001

// ELITZUR-A001 Module 1: Exact Pythagorean Beam-Splitters & Q30 Fixed-Point Interferometer Arithmetic.
// Every beam-splitter angle theta_N ~= pi / (2*N) is realized by an exact integer Pythagorean triple
// (p, q, s) satisfying p^2 + q^2 == s^2 (compile-time asserted!), giving exact unitary rotations
//   U(p, q, s) = (1 / s) * [[p, -q], [q, p]]
// over Q30 fixed-point integer amplitudes (ELZ_ONE = 2^30) with i128 intermediate products.
// Zero floats, zero heap allocations, zero `do` statements.

ELZ_SHIFT :: 30
ELZ_ONE   :: i64(1) << ELZ_SHIFT

Pythag_Splitter :: struct {
	n: u32,
	p: i64,
	q: i64,
	s: i64,
}

SP_N2   :: Pythag_Splitter{2,   4684659, 4684660, 6625109}
SP_N4   :: Pythag_Splitter{4,   1590833,  658944, 1721905}
SP_N8   :: Pythag_Splitter{8,    628904,  125097,  641225}
SP_N16  :: Pythag_Splitter{16,   837031,   82440,  841081}
SP_N32  :: Pythag_Splitter{32,  1917069,   94180, 1919381}
SP_N64  :: Pythag_Splitter{64,  2791464,   68527, 2792305}
SP_N128 :: Pythag_Splitter{128,   13284,     163,   13285}
SP_N256 :: Pythag_Splitter{256,  106275,     652,  106277}

#assert(i128(SP_N2.p)*i128(SP_N2.p)     + i128(SP_N2.q)*i128(SP_N2.q)     == i128(SP_N2.s)*i128(SP_N2.s))
#assert(i128(SP_N4.p)*i128(SP_N4.p)     + i128(SP_N4.q)*i128(SP_N4.q)     == i128(SP_N4.s)*i128(SP_N4.s))
#assert(i128(SP_N8.p)*i128(SP_N8.p)     + i128(SP_N8.q)*i128(SP_N8.q)     == i128(SP_N8.s)*i128(SP_N8.s))
#assert(i128(SP_N16.p)*i128(SP_N16.p)   + i128(SP_N16.q)*i128(SP_N16.q)   == i128(SP_N16.s)*i128(SP_N16.s))
#assert(i128(SP_N32.p)*i128(SP_N32.p)   + i128(SP_N32.q)*i128(SP_N32.q)   == i128(SP_N32.s)*i128(SP_N32.s))
#assert(i128(SP_N64.p)*i128(SP_N64.p)   + i128(SP_N64.q)*i128(SP_N64.q)   == i128(SP_N64.s)*i128(SP_N64.s))
#assert(i128(SP_N128.p)*i128(SP_N128.p) + i128(SP_N128.q)*i128(SP_N128.q) == i128(SP_N128.s)*i128(SP_N128.s))
#assert(i128(SP_N256.p)*i128(SP_N256.p) + i128(SP_N256.q)*i128(SP_N256.q) == i128(SP_N256.s)*i128(SP_N256.s))

// Exact small-angle Pythagorean phase jitter factors (cos(dphi), sin(dphi)) for decoherence crucible!
Phase_Step :: struct {
	cp: i64,
	sq: i64,
	s:  i64,
}
PHASE_NONE  :: Phase_Step{1, 0, 1}
PHASE_2DEG  :: Phase_Step{1599, 80, 1601} // 1599^2 + 80^2 = 2563201 = 1601^2 (~2.86 deg)
PHASE_6DEG  :: Phase_Step{399, 40, 401}   // 399^2 + 40^2 = 160801 = 401^2 (~5.72 deg)
PHASE_11DEG :: Phase_Step{99, 20, 101}    // 99^2 + 20^2 = 10201 = 101^2 (~11.42 deg)
#assert(1599*1599 + 80*80 == 1601*1601)
#assert(399*399 + 40*40 == 401*401)
#assert(99*99 + 20*20 == 101*101)

Zi64 :: struct {
	re: i64,
	im: i64,
}
#assert(size_of(Zi64) == 16)

round_div_i128 :: #force_inline proc "contextless" (num, den: i128) -> i64 {
	if den == 1 { return i64(num) }
	half := den >> 1
	if num >= 0 {
		return i64((num + half) / den)
	}
	return i64(-(((-num) + half) / den))
}

// Exact real beam-splitter rotation (a', b') = (1/s) * (p*a - q*b, q*a + p*b).
apply_splitter_real :: #force_inline proc "contextless" (a, b: i64, sp: Pythag_Splitter) -> (na, nb: i64) {
	p, q, s := i128(sp.p), i128(sp.q), i128(sp.s)
	ia, ib := i128(a), i128(b)
	na = round_div_i128(p * ia - q * ib, s)
	nb = round_div_i128(q * ia + p * ib, s)
	return na, nb
}

// Exact complex beam-splitter rotation on Zi64 modes.
apply_splitter_complex :: #force_inline proc "contextless" (a, b: Zi64, sp: Pythag_Splitter) -> (na, nb: Zi64) {
	na.re, nb.re = apply_splitter_real(a.re, b.re, sp)
	na.im, nb.im = apply_splitter_real(a.im, b.im, sp)
	return na, nb
}

// Multiply complex amplitude by exact unit Pythagorean phase (cp + sgn*i*sq) / s.
apply_phase_step :: #force_inline proc "contextless" (z: Zi64, ps: Phase_Step, sgn: i64) -> Zi64 {
	if ps.sq == 0 { return z }
	cp := i128(ps.cp)
	sq := i128(ps.sq * sgn)
	s  := i128(ps.s)
	re := round_div_i128(cp * i128(z.re) - sq * i128(z.im), s)
	im := round_div_i128(cp * i128(z.im) + sq * i128(z.re), s)
	return {re, im}
}

// Convert Q60 squared amplitude to parts-per-million (0 .. 1_000_000) via exact bit-shift.
q60_to_ppm :: #force_inline proc "contextless" (q60: i128) -> u32 {
	sh := uint(2 * ELZ_SHIFT) // 60
	return u32((q60 * i128(1_000_000) + (i128(1) << (sh - 1))) >> sh)
}

real_prob_q60 :: #force_inline proc "contextless" (a: i64) -> i128 {
	ia := i128(a)
	return ia * ia
}

complex_prob_q60 :: #force_inline proc "contextless" (z: Zi64) -> i128 {
	r, im := i128(z.re), i128(z.im)
	return r * r + im * im
}

// Exact integer square root of non-negative u128 (Newton-Raphson, zero floats!).
isqrt_u128 :: proc "contextless" (n: u128) -> u128 {
	if n == 0 { return 0 }
	x := n
	y := (x + 1) >> 1
	for y < x {
		x = y
		y = (x + n / x) >> 1
	}
	return x
}

// Compute Q30 amplitude transmission t = floor(2^30 * sqrt(1 - opacity_ppm / 1_000_000)) purely in integers!
transmission_q30_from_opacity_ppm :: proc "contextless" (opacity_ppm: u32) -> i64 {
	if opacity_ppm >= 1_000_000 { return 0 }
	if opacity_ppm == 0 { return ELZ_ONE }
	trans_ppm := u128(1_000_000 - opacity_ppm)
	// Want sqrt(trans_ppm / 1_000_000) * 2^30 = sqrt((trans_ppm * 2^60) / 1_000_000)
	scaled := (trans_ppm << 60) / u128(1_000_000)
	return i64(isqrt_u128(scaled))
}

// Deterministic xorshift64* PRNG for Monte Carlo minefield & gel sweeps.
elz_rng_next :: #force_inline proc "contextless" (s: ^u64) -> u64 {
	x := s^
	x ~= x >> 12
	x ~= x << 25
	x ~= x >> 27
	s^ = x
	return x * 2685821657736338717
}
