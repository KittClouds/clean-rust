package catbox

import "core:math/bits"

// (a + b z + c z^2 + d z^3) / sqrt(2)^sde with z = e^(i pi/4), z^4 = -1; the sde is shared by a whole state.
Octava :: [4]i64

// Largest coefficient for which two squared magnitudes compare exactly in 128 bits (64 M^4 < 2^127), and the largest
// sde for which the norm 2^sde stays inside i64 with room for one more gate.
SAFE_M_I128 :: i64(1_276_901_416)
SAFE_MAX_SDE :: i32(61)

MAX_QUBITS :: 6
SIZE :: 1 << MAX_QUBITS

// u + v sqrt 2
Zsqrt2 :: struct {
	u, v: i64,
}

// (u + v sqrt 2) / 2^shift
Exact :: struct {
	using num: Zsqrt2,
	shift:     i32,
}

// A gate that would leave the safe range sets status and changes nothing; so does every gate after it.
State :: struct {
	amp:    [SIZE]Octava, // qubit q is bit q of the index
	sde:    i32,
	n:      uint, // qubits
	ops:    u32,
	status: Catbox_Status,
}

oct_mul_z :: #force_inline proc "contextless" (x: Octava) -> Octava { return {-x[3], x[0], x[1], x[2]} }

oct_mul_z_pow :: #force_inline proc "contextless" (x: Octava, r: u32) -> (y: Octava) {
	y = x
	if r & 1 != 0 { y = {-y[3], y[0], y[1], y[2]} }
	if r & 2 != 0 { y = {-y[2], -y[3], y[0], y[1]} }
	if r & 4 != 0 { y = -y }
	return
}

oct_conj :: #force_inline proc "contextless" (x: Octava) -> Octava { return {x[0], -x[3], -x[2], -x[1]} }

oct_mul_sqrt2 :: #force_inline proc "contextless" (x: Octava) -> Octava {
	return {x[1] - x[3], x[0] + x[2], x[1] + x[3], x[2] - x[0]}
}

oct_is_div_sqrt2 :: #force_inline proc "contextless" (x: Octava) -> bool { return ((x[0] ~ x[2]) | (x[1] ~ x[3])) & 1 == 0 }

// Only for x with oct_is_div_sqrt2.
oct_div_sqrt2 :: #force_inline proc "contextless" (x: Octava) -> Octava {
	y := oct_mul_sqrt2(x)
	return {y[0] >> 1, y[1] >> 1, y[2] >> 1, y[3] >> 1}
}

oct_norm_sq :: #force_inline proc "contextless" (x: Octava) -> Zsqrt2 {
	a, b, c, d := x[0], x[1], x[2], x[3]
	return {a * a + b * b + c * c + d * d, a * b - a * d + b * c + c * d}
}

// Sign of p - q, exact when both are squared magnitudes of coefficients up to SAFE_M_I128.
cmp_zsqrt2 :: proc "contextless" (p, q: Zsqrt2) -> int {
	du, dv := i128(p.u) - i128(q.u), i128(p.v) - i128(q.v)
	switch {
	case du == 0 && dv == 0:
		return 0
	case du >= 0 && dv >= 0:
		return 1
	case du <= 0 && dv <= 0:
		return -1
	}
	return 1 if (du * du > (dv * dv) << 1) == (du > 0) else -1
}

// Sign of x - whole.
exact_cmp :: proc "contextless" (x: Exact, whole: i64) -> int { return cmp_zsqrt2(x.num, {whole << uint(x.shift), 0}) }

exact_add :: proc "contextless" (x, y: Exact) -> Exact {
	top := max(x.shift, y.shift)
	a, b := uint(top - x.shift), uint(top - y.shift)
	return {{x.u << a + y.u << b, x.v << a + y.v << b}, top}
}

exact_neg :: proc "contextless" (x: Exact) -> Exact { return {{-x.u, -x.v}, x.shift} }

@(private)
size_of_state :: #force_inline proc "contextless" (s: ^State) -> int { return 1 << min(s.n, MAX_QUBITS) }

@(private)
sde_reduce :: proc "contextless" (s: ^State) {
	size := size_of_state(s)
	for s.sde > 0 {
		odd := i64(0)
		for x in s.amp[:size] { odd |= (x[0] ~ x[2]) | (x[1] ~ x[3]) }
		if odd & 1 == 1 { return }
		for &x in s.amp[:size] { x = oct_div_sqrt2(x) }
		s.sde -= 1
	}
}

// Norm exactly one, coefficients and sde inside the safe range.
check_state_admissible :: proc "contextless" (s: ^State) -> Catbox_Status {
	if s.status >= .REFUSED_OVERFLOW { return s.status }
	if s.n < 1 || s.n > MAX_QUBITS || s.sde < 0 || s.sde > SAFE_MAX_SDE { return .REFUSED_OVERFLOW }
	u, v := i128(0), i128(0)
	for x, i in s.amp {
		for c in x {
			if c > SAFE_M_I128 || c < -SAFE_M_I128 { return .REFUSED_OVERFLOW }
			if c != 0 && i >= size_of_state(s) { return .REFUSED_NON_UNITARY }
		}
		m := oct_norm_sq(x)
		u += i128(m.u)
		v += i128(m.v)
	}
	return .OK_COHERENT if u == i128(1) << uint(s.sde) && v == 0 else .REFUSED_NON_UNITARY
}

@(private)
gate :: #force_inline proc "contextless" (s: ^State, a: uint, b: uint = 0) -> bool {
	if s.status >= .REFUSED_OVERFLOW { return false }
	if a >= s.n || b >= s.n {
		s.status = .REFUSED_OVERFLOW
		return false
	}
	s.ops += 1
	return true
}

apply_H :: proc "contextless" (s: ^State, q: uint) {
	if s.sde >= SAFE_MAX_SDE && s.status < .REFUSED_OVERFLOW { s.status = .REFUSED_OVERFLOW }
	if !gate(s, q) { return }
	bit := 1 << q
	for x in 0 ..< size_of_state(s) {
		if x & bit != 0 { continue }
		a, b := s.amp[x & (SIZE - 1)], s.amp[(x | bit) & (SIZE - 1)]
		s.amp[x & (SIZE - 1)] = a + b
		s.amp[(x | bit) & (SIZE - 1)] = a - b
	}
	s.sde += 1
	sde_reduce(s)
}

apply_X :: proc "contextless" (s: ^State, q: uint) {
	if !gate(s, q) { return }
	bit := 1 << q
	for x in 0 ..< size_of_state(s) {
		if x & bit == 0 { s.amp[x], s.amp[x | bit] = s.amp[x | bit], s.amp[x] }
	}
}

apply_Z :: proc "contextless" (s: ^State, q: uint) { apply_Rz_octant(s, q, 4) }

// Phase z^r on the ones of qubit q.
apply_Rz_octant :: proc "contextless" (s: ^State, q: uint, r: u32) {
	if !gate(s, q) { return }
	for &a, x in s.amp[:size_of_state(s)] {
		if x >> q & 1 == 1 { a = oct_mul_z_pow(a, r) }
	}
}

apply_CNOT :: proc "contextless" (s: ^State, control, target: uint) {
	if !gate(s, control, target) { return }
	bit := 1 << target
	for x in 0 ..< size_of_state(s) {
		if x >> control & 1 == 1 && x & bit == 0 { s.amp[x], s.amp[x | bit] = s.amp[x | bit], s.amp[x] }
	}
}

// Phase z^r where both qubits are one.
apply_CRz :: proc "contextless" (s: ^State, control, target: uint, r: u32) {
	if !gate(s, control, target) { return }
	for &a, x in s.amp[:size_of_state(s)] {
		if (x >> control) & (x >> target) & 1 == 1 { a = oct_mul_z_pow(a, r) }
	}
}

// Turns qubit q by 45 degrees times r about the X axis: H Rz(r) H.
apply_rot_x :: proc "contextless" (s: ^State, q: uint, r: u32) {
	apply_H(s, q)
	apply_Rz_octant(s, q, r)
	apply_H(s, q)
}

apply_M1_rot45 :: proc "contextless" (s: ^State, q: uint) { apply_rot_x(s, q, 1) }

// All qubits zero.
state_zero :: proc "contextless" (s: ^State, n: uint) {
	s^ = {n = n}
	s.amp[0] = {1, 0, 0, 0}
	if n < 1 || n > MAX_QUBITS { s.status = .REFUSED_OVERFLOW }
}

// (|0..0> + z^r |1..1>) / sqrt 2 on the first n_cat qubits, the others zero.
prepare_cat_box :: proc "contextless" (s: ^State, n_total, n_cat: uint, octant_r: u32) {
	state_zero(s, n_total)
	if n_cat < 1 || n_cat > n_total { s.status = .REFUSED_OVERFLOW }
	apply_H(s, 0)
	for q in 1 ..< n_cat { apply_CNOT(s, 0, q) }
	if octant_r & 7 != 0 { apply_Rz_octant(s, 0, octant_r) }
}

// Signed sum of the squared magnitudes: plus where the qubits in mask hold an even number of ones.
parity_z :: proc "contextless" (s: ^State, mask: uint) -> (e: Exact) {
	for a, x in s.amp[:size_of_state(s)] {
		m := oct_norm_sq(a)
		sign := i64(1) - 2 * i64(bits.count_ones(uint(x) & mask) & 1)
		e.u += sign * m.u
		e.v += sign * m.v
	}
	e.shift = s.sde
	return
}

// Chance of finding qubit q as `value`.
probability :: proc "contextless" (s: ^State, q: uint, value: int) -> (e: Exact) {
	for a, x in s.amp[:size_of_state(s)] {
		if x >> q & 1 != value { continue }
		m := oct_norm_sq(a)
		e.u += m.u
		e.v += m.v
	}
	e.shift = s.sde
	return
}

// Chances of all cat qubits zero (alive) and all one (dead).
open_box_z_marginals :: proc "contextless" (s: ^State, n_cat: uint) -> (alive, dead: Exact) {
	mask := 1 << n_cat - 1
	for a, x in s.amp[:size_of_state(s)] {
		m := oct_norm_sq(a)
		if x & mask == 0 {
			alive.u += m.u
			alive.v += m.v
		} else if x & mask == mask {
			dead.u += m.u
			dead.v += m.v
		}
	}
	alive.shift, dead.shift = s.sde, s.sde
	return
}

// Mean of X on each of the first n_cat qubits, multiplied together. Uses the state up.
global_x_parity_expectation :: proc "contextless" (s: ^State, n_cat: uint) -> Exact {
	for q in 0 ..< n_cat { apply_H(s, q) }
	return parity_z(s, 1 << n_cat - 1)
}
