package ak

import "core:math/bits"

// Exact arithmetic in Z[zeta, 1 over sqrt(2)] with zeta = e^(i pi over 4), so zeta^4 = -1.
// An Octava (a, b, c, d) is a + b*zeta + c*zeta^2 + d*zeta^3. A state keeps one shared exponent sde: every amplitude
// is its Octava over sqrt(2)^sde.

Octava :: [4]i64

ZERO :: Octava{0, 0, 0, 0}
ONE  :: Octava{1, 0, 0, 0}

SAFE_M_I128  :: i64(1_276_901_416) // largest M with 64 * M^4 < 2^127
SAFE_MAX_SDE :: i32(61)
MAX_QUBITS   :: 7
MAX_AMPS     :: 128

State :: struct #align(64) {
	amp: [MAX_AMPS]Octava, // qubit q is bit q of the index; entries from 1 << n on are not used
	n:   i32,
	sde: i32,
}

oct_mul_z :: #force_inline proc "contextless" (x: Octava) -> Octava {
	return {-x[3], x[0], x[1], x[2]}
}

oct_conj :: #force_inline proc "contextless" (x: Octava) -> Octava {
	return {x[0], -x[3], -x[2], -x[1]}
}

oct_mul_sqrt2 :: #force_inline proc "contextless" (x: Octava) -> Octava {
	return {x[1] - x[3], x[0] + x[2], x[1] + x[3], x[2] - x[0]}
}

oct_is_div_sqrt2 :: #force_inline proc "contextless" (x: Octava) -> bool {
	return ((x[0] ~ x[2]) | (x[1] ~ x[3])) & 1 == 0
}

// Exact only when oct_is_div_sqrt2 holds.
oct_div_sqrt2 :: #force_inline proc "contextless" (x: Octava) -> Octava {
	return {(x[1] - x[3]) >> 1, (x[0] + x[2]) >> 1, (x[1] + x[3]) >> 1, (x[2] - x[0]) >> 1}
}

// With coefficients up to SAFE_M_I128 every result fits: four products of at most M^2 stay below 2^63.
oct_mul :: #force_inline proc "contextless" (x, y: Octava) -> Octava {
	return {
		x[0] * y[0] - x[1] * y[3] - x[2] * y[2] - x[3] * y[1],
		x[0] * y[1] + x[1] * y[0] - x[2] * y[3] - x[3] * y[2],
		x[0] * y[2] + x[1] * y[1] + x[2] * y[0] - x[3] * y[3],
		x[0] * y[3] + x[1] * y[2] + x[2] * y[1] + x[3] * y[0],
	}
}

// |x|^2 = u + v*sqrt(2). Same bound as oct_mul.
oct_norm_sq :: #force_inline proc "contextless" (x: Octava) -> (u, v: i64) {
	a, b, c, d := x[0], x[1], x[2], x[3]
	return a * a + b * b + c * c + d * d, a * b - a * d + b * c + c * d
}

oct_in_range :: #force_inline proc "contextless" (x: Octava) -> bool {
	bad := false
	for c in x {
		bad |= c > SAFE_M_I128 || c < -SAFE_M_I128
	}
	return !bad
}

// Sign of (u1 + v1*sqrt(2)) - (u2 + v2*sqrt(2)). ok is false when a square would not fit in i128.
cmp_zsqrt2 :: proc "contextless" (u1, v1, u2, v2: i64) -> (sign: int, ok: bool) {
	MAX_DU :: i128(13_043_817_825_332_782_212) // du^2 < 2^127
	MAX_DV :: i128(9_223_372_036_854_775_807)  // 2*dv^2 < 2^127
	du := i128(u1) - i128(u2)
	dv := i128(v1) - i128(v2)
	if du == 0 && dv == 0 { return 0, true }
	if du >= 0 && dv >= 0 { return 1, true }
	if du <= 0 && dv <= 0 { return -1, true }
	if du > MAX_DU || du < -MAX_DU || dv > MAX_DV || dv < -MAX_DV { return 0, false }
	bigger_u := du * du > (dv * dv) << 1 // never equal: sqrt(2) is irrational
	return 1 if bigger_u == (du > 0) else -1, true
}

// Norm check of a whole state. It cannot see errors that keep the norm, such as a wrong sign.
check_state_admissible :: proc "contextless" (st: ^State) -> Status {
	if st.n < 1 || st.n > MAX_QUBITS || st.sde < 0 || st.sde > SAFE_MAX_SDE { return .REFUSED_OVERFLOW }
	sum_u, sum_v: i128
	for x in st.amp[:1 << uint(st.n)] {
		if !oct_in_range(x) { return .REFUSED_OVERFLOW }
		u, v := oct_norm_sq(x)
		sum_u += i128(u)
		sum_v += i128(v)
	}
	if sum_u != i128(1) << uint(st.sde) || sum_v != 0 { return .REFUSED_NON_UNITARY }
	return .OK_EXACT
}

// Takes out shared factors of sqrt(2), so equal states have equal bytes.
sde_reduce :: proc "contextless" (vec: []Octava, sde: i32) -> i32 {
	s := sde
	for s > 0 {
		all_even := true
		for x in vec {
			all_even &= oct_is_div_sqrt2(x)
		}
		if !all_even { break }
		for &x in vec {
			x = oct_div_sqrt2(x)
		}
		s -= 1
	}
	return s
}

// Computational basis state with n qubits.
state_init :: proc "contextless" (st: ^State, n: int, index: int = 0) -> Status {
	if n < 1 || n > MAX_QUBITS || index < 0 || index >= 1 << uint(n) { return .REFUSED_OVERFLOW }
	st^ = {}
	st.n = i32(n)
	st.amp[index] = ONE
	return .OK_EXACT
}

state_equal :: proc "contextless" (x, y: ^State) -> bool {
	if x.n != y.n || x.sde != y.sde || x.n < 1 || x.n > MAX_QUBITS { return false }
	for i in 0..<1 << uint(x.n) {
		if x.amp[i] != y.amp[i] { return false }
	}
	return true
}

// Every gate checks its arguments and all coefficients first. A refused gate leaves the state as it was.
@(private)
gate_ready :: proc "contextless" (st: ^State, q: int) -> Status {
	if st.n < 1 || st.n > MAX_QUBITS || q < 0 || q >= int(st.n) || st.sde < 0 || st.sde > SAFE_MAX_SDE { return .REFUSED_OVERFLOW }
	for x in st.amp[:1 << uint(st.n)] {
		if !oct_in_range(x) { return .REFUSED_OVERFLOW }
	}
	return .OK_EXACT
}

@(private)
gate_ready_pair :: proc "contextless" (st: ^State, ctrl, targ: int) -> Status {
	if ctrl < 0 || ctrl >= int(st.n) { return .REFUSED_OVERFLOW }
	if ctrl == targ { return .REFUSED_NON_UNITARY }
	return gate_ready(st, targ)
}

// Twice the same unscaled step doubles every amplitude, which undoes a step that ended out of range.
@(private)
halve :: proc "contextless" (vec: []Octava) {
	for &x in vec {
		x = {x[0] >> 1, x[1] >> 1, x[2] >> 1, x[3] >> 1}
	}
}

@(private)
raw_H :: proc "contextless" (vec: []Octava, bit: int) {
	for x in 0..<len(vec) {
		if x & bit == 0 {
			a, b := vec[x], vec[x | bit]
			vec[x], vec[x | bit] = a + b, a - b
		}
	}
}

@(private)
settle :: proc "contextless" (st: ^State) -> bool {
	s := sde_reduce(st.amp[:1 << uint(st.n)], st.sde + 1)
	if s > SAFE_MAX_SDE { return false }
	st.sde = s
	return true
}

apply_H :: proc "contextless" (st: ^State, q: int) -> Status {
	if e := gate_ready(st, q); e != .OK_EXACT { return e }
	vec := st.amp[:1 << uint(st.n)]
	raw_H(vec, 1 << uint(q))
	if settle(st) { return .OK_EXACT }
	raw_H(vec, 1 << uint(q))
	halve(vec)
	return .REFUSED_OVERFLOW
}

apply_X :: proc "contextless" (st: ^State, q: int) -> Status {
	if e := gate_ready(st, q); e != .OK_EXACT { return e }
	bit := 1 << uint(q)
	for x in 0..<1 << uint(st.n) {
		if x & bit == 0 { st.amp[x], st.amp[x | bit] = st.amp[x | bit], st.amp[x] }
	}
	return .OK_EXACT
}

apply_CNOT :: proc "contextless" (st: ^State, ctrl, targ: int) -> Status {
	if e := gate_ready_pair(st, ctrl, targ); e != .OK_EXACT { return e }
	cb, tb := 1 << uint(ctrl), 1 << uint(targ)
	for x in 0..<1 << uint(st.n) {
		if x & cb != 0 && x & tb == 0 { st.amp[x], st.amp[x | tb] = st.amp[x | tb], st.amp[x] }
	}
	return .OK_EXACT
}

// diag(1, zeta^r)
apply_phase :: proc "contextless" (st: ^State, q: int, r: int) -> Status {
	if e := gate_ready(st, q); e != .OK_EXACT { return e }
	bit := 1 << uint(q)
	for x in 0..<1 << uint(st.n) {
		if x & bit == 0 { continue }
		for _ in 0..<r & 7 {
			st.amp[x] = oct_mul_z(st.amp[x])
		}
	}
	return .OK_EXACT
}

apply_Z :: proc "contextless" (st: ^State, q: int) -> Status {
	return apply_phase(st, q, 4)
}

// A product of Pauli matrices. Bit k of x and z belongs to qubit k; both bits set mean Y = i*X*Z.
Pauli :: struct {
	x, z: u8,
}

pauli_apply :: proc "contextless" (st: ^State, p: Pauli) -> Status {
	if e := gate_ready(st, 0); e != .OK_EXACT { return e }
	if int(p.x | p.z) >> uint(st.n) != 0 { return .REFUSED_OVERFLOW }
	old := st.amp
	ys := bits.count_ones(p.x & p.z)
	for a, k in old[:1 << uint(st.n)] {
		v := a
		if bits.count_ones(u8(k) & p.z) & 1 != 0 { v = -v }
		for _ in 0..<ys { v = oct_mul_z(oct_mul_z(v)) }
		st.amp[k ~ int(p.x)] = v
	}
	return .OK_EXACT
}

// Letter k of the string acts on qubit q0 + k.
pauli_parse :: proc "contextless" (str: string, q0: int = 0) -> (p: Pauli, ok: bool) {
	if q0 < 0 || q0 + len(str) > MAX_QUBITS { return {}, false }
	for c, k in transmute([]u8)str {
		bit := u8(1) << uint(q0 + k)
		switch c {
		case 'I':
		case 'X': p.x |= bit
		case 'Y': p.x |= bit; p.z |= bit
		case 'Z': p.z |= bit
		case: return {}, false
		}
	}
	return p, true
}

apply_pauli_str :: proc "contextless" (st: ^State, str: string, q0: int = 0) -> Status {
	p, ok := pauli_parse(str, q0)
	return pauli_apply(st, p) if ok else .REFUSED_OVERFLOW
}
