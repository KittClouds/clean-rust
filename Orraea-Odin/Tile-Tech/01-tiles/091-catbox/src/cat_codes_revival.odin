package catbox

import "core:math/bits"

// Three-qubit cat with one fault: 0 none, 1..3 a flipped qubit, 4..6 a flipped phase. Repairs what the parities show.
// value = <XXX> afterwards; result = syndrome. A flipped phase shows nothing and turns the sign.
cat3_fault :: proc "contextless" (fault: u32) -> Outcome {
	s: State
	prepare_cat_box(&s, 3, 3, 0)
	switch {
	case fault == 0:
	case fault <= 3:
		apply_X(&s, uint(fault - 1))
	case fault <= 6:
		apply_Z(&s, uint(fault - 4))
	case:
		s.status = .REFUSED_OVERFLOW
	}
	syndrome, clear := z_syndrome(&s, 3)
	if !clear && s.status < .REFUSED_OVERFLOW { s.status = .REFUSED_NON_UNITARY }
	z_repair(&s, 3, syndrome)
	e := global_x_parity_expectation(&s, 3)
	return finish(&s, e, u64(syndrome), .OK_REPAIRED if syndrome != 0 else .OK_COHERENT)
}

Code :: enum u8 {
	UNENCODED,
	CAT3,
	CAT5,
	PERFECT5,
	CAT3_COUNTED, // the four above count errors by weight; these four follow every error pattern
	CAT5_COUNTED,
	PERFECT5_COUNTED, // corrects the lightest error, blind to the bias
	PERFECT5_AWARE, // corrects the likeliest error for the given rates
}

// Largest log2 of the denominator D for which D^5 stays inside i64.
MAX_LOG_DEN :: 12

// Chance of a wrong logical answer when every qubit flips its bit with px/D or its phase with pz/D, never both.
// Numerator over D^5, D = 2^log_den.
//
// The first four are the charter's polynomials: success only for errors the code is built to correct. That is too strict:
// two phase flips on a cat cancel, and some heavy errors on the perfect code do no harm. The counted ones add up all 243
// patterns of five qubits, or 27 of three.
logical_failure :: proc "contextless" (code: Code, px, pz: u32, log_den: u32) -> (fail: i64, status: Catbox_Status) {
	if log_den > MAX_LOG_DEN { return 0, .REFUSED_OVERFLOW }
	den := i128(1) << log_den
	x, z := i128(px), i128(pz)
	i := den - x - z
	if i < 0 { return 0, .REFUSED_NON_UNITARY }
	whole := i128(1) << (5 * log_den)
	good := i128(0)
	switch code {
	case .UNENCODED:
		good = i << (4 * log_den)
	case .CAT3:
		good = (i * i * i + 3 * i * i * x) << (2 * log_den)
	case .CAT5:
		good = i * i * i * (i * i + 5 * i * x + 10 * x * x)
	case .PERFECT5:
		good = i * i * i * i * (i + 5 * (x + z))
	case .CAT3_COUNTED:
		good = cat_successes(3, i, x, z) << (2 * log_den)
	case .CAT5_COUNTED:
		good = cat_successes(5, i, x, z)
	case .PERFECT5_COUNTED, .PERFECT5_AWARE:
		good = perfect_successes(i, x, z, code == .PERFECT5_AWARE)
	}
	return i64(whole - good), .OK_COHERENT
}

// Walks all assignments of nothing, bit flip or phase flip to n qubits.
Pattern :: struct {
	flips, phases: uint,
	weight:        i128,
}

@(private)
pattern_at :: proc "contextless" (index: int, n: uint, i, x, z: i128) -> (p: Pattern, valid: bool) {
	p.weight = 1
	for q in 0 ..< n {
		switch index >> (2 * q) & 3 {
		case 0:
			p.weight *= i
		case 1:
			p.flips |= 1 << q
			p.weight *= x
		case 2:
			p.phases |= 1 << q
			p.weight *= z
		case:
			return {}, false
		}
	}
	return p, true
}

@(private)
cat_successes :: proc "contextless" (n: uint, i, x, z: i128) -> (good: i128) {
	for index in 0 ..< 1 << (2 * n) {
		p := pattern_at(index, n, i, x, z) or_continue
		if 2 * uint(bits.count_ones(p.flips)) < n && bits.count_ones(p.phases) & 1 == 0 { good += p.weight }
	}
	return
}

@(private)
odd :: #force_inline proc "contextless" (x: uint) -> uint { return bits.count_ones(x) & 1 }

// The checks of the five-qubit code are XZZXI and its turns; bit g tells whether the error anticommutes with check g.
perfect_syndrome :: proc "contextless" (flips, phases: uint) -> (syndrome: uint) {
	for g in uint(0) ..< 4 {
		gx := (0b01001 << g | 0b01001 >> (5 - g)) & 31
		gz := (0b00110 << g | 0b00110 >> (5 - g)) & 31
		syndrome |= (odd(flips & uint(gz)) ~ odd(phases & uint(gx))) << g
	}
	return
}

@(private)
perfect_successes :: proc "contextless" (i, x, z: i128, aware: bool) -> (good: i128) {
	// A flip pattern anticommutes with logical Z = ZZZZZ when it is odd, a phase pattern with logical X = XXXXX.
	logical :: proc "contextless" (flips, phases: uint) -> uint { return odd(flips) | odd(phases) << 1 }
	fix: [16]uint // logical class of the lightest error for each syndrome
	for q in uint(0) ..< 5 {
		b := uint(1) << q
		fix[perfect_syndrome(b, 0) & 15] = logical(b, 0)
		fix[perfect_syndrome(0, b) & 15] = logical(0, b)
		fix[perfect_syndrome(b, b) & 15] = logical(b, b)
	}
	weight: [16][4]i128
	for index in 0 ..< 1 << 10 {
		p := pattern_at(index, 5, i, x, z) or_continue
		weight[perfect_syndrome(p.flips, p.phases) & 15][logical(p.flips, p.phases) & 3] += p.weight
	}
	for w, s in weight {
		good += max(w[0], w[1], w[2], w[3]) if aware else w[fix[s] & 3]
	}
	return
}

// value = failures over 2^den_shift for one code.
biased_poly :: proc "contextless" (code: Code, log_den, px, pz: u32) -> Outcome {
	fail, status := logical_failure(code, px, pz, log_den)
	if status != .OK_COHERENT { return {status = status} }
	return {value = {{fail, 0}, i32(5 * log_den)}, status = .OK_DECOHERED}
}

// Three-qubit cat and one box qubit in |+>, coupled by a controlled quarter turn on every tick. value = <XXX>.
poincare :: proc "contextless" (ticks: u32) -> Outcome {
	s: State
	prepare_cat_box(&s, 4, 3, 0)
	apply_H(&s, 3)
	for _ in 0 ..< min(ticks, 255) { apply_CRz(&s, 0, 3, 2) }
	e := global_x_parity_expectation(&s, 3)
	return finish(&s, e, 0, .OK_REVERSED if ticks & 3 == 0 else .OK_COHERENT)
}

MAX_BATH_TICKS :: 12

// The same cat in an open bath: every tick brings two fresh qubits in |+>, one coupled by a quarter turn and one by its
// reverse, and both leave. value = <X..X> = 2^-ticks, because the overlaps (1 + i)/2 and (1 - i)/2 multiply to one half.
open_bath :: proc "contextless" (ticks: u32) -> Outcome {
	if ticks > MAX_BATH_TICKS { return {status = .REFUSED_OVERFLOW} }
	s: State
	total, sde, ops := Octava{1, 0, 0, 0}, i32(0), u32(0)
	for _ in 0 ..< ticks {
		for r in ([2]u32{2, 6}) {
			o, e := overlap(&s, r)
			total = oct_mul(total, o)
			sde += e
			ops += s.ops
		}
	}
	// real part: a + (b - d) / sqrt 2, over 2^(sde / 2); b and d are zero here
	shift := sde >> 1
	for total[0] & 1 == 0 {
		total[0] >>= 1
		shift -= 1
	}
	if total[1] != 0 || total[2] != 0 || total[3] != 0 { return {status = .REFUSED_NON_UNITARY} }
	if ticks != 0 && check_state_admissible(&s) != .OK_COHERENT { return {status = check_state_admissible(&s)} }
	return {{{total[0], 0}, shift}, 0, .OK_DECOHERED if ticks != 0 else .OK_COHERENT, ops}
}

// Up to two ticks of the open bath on a two-qubit cat with all its bath qubits kept.
open_bath_in_full :: proc "contextless" (ticks: uint) -> Outcome {
	s: State
	if ticks > 2 { return {status = .REFUSED_OVERFLOW} }
	prepare_cat_box(&s, 2 + 2 * ticks, 2, 0)
	for t in 0 ..< ticks {
		for r, i in ([2]u32{2, 6}) {
			q := 2 + 2 * t + uint(i)
			apply_H(&s, q)
			apply_CRz(&s, 0, q, r)
		}
	}
	e := global_x_parity_expectation(&s, 2)
	return finish(&s, e, 0, .OK_DECOHERED)
}
