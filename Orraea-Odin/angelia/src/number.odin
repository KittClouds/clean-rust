// Exact numbers and states. Everything is a whole number; nothing here can allocate.
package angelia

// a + b*w + c*w^2 + d*w^3 with w = e^(i*pi/4), so w^4 = -1. The same numbers as in epr and catbox.
Num :: [4]i64

mul :: #force_inline proc "contextless" (x, y: Num) -> Num {
	return {
		x[0] * y[0] - x[1] * y[3] - x[2] * y[2] - x[3] * y[1],
		x[0] * y[1] + x[1] * y[0] - x[2] * y[3] - x[3] * y[2],
		x[0] * y[2] + x[1] * y[1] + x[2] * y[0] - x[3] * y[3],
		x[0] * y[3] + x[1] * y[2] + x[2] * y[1] + x[3] * y[0],
	}
}
conj :: #force_inline proc "contextless" (x: Num) -> Num {return {x[0], -x[3], -x[2], -x[1]}}
turned :: #force_inline proc "contextless" (x: Num) -> Num {return {-x[3], x[0], x[1], x[2]}}

// (u + v*sqrt 2) / 2^k. Kept short: k is as small as it can be, so equal values are equal structs.
Real :: struct {
	u, v: i64,
	k:    int,
}

real :: proc "contextless" (u, v: i64, k: int) -> Real {
	u, v, k := u, v, k
	for k > 0 && (u | v) & 1 == 0 {u, v, k = u >> 1, v >> 1, k - 1}
	return {u, v, k}
}
plus :: proc "contextless" (a, b: Real) -> Real {
	k := max(a.k, b.k)
	i, j := uint(k - a.k), uint(k - b.k)
	return real(a.u << i + b.u << j, a.v << i + b.v << j, k)
}
times :: proc "contextless" (a, b: Real) -> Real {return real(a.u * b.u + 2 * a.v * b.v, a.u * b.v + a.v * b.u, a.k + b.k)}
scaled :: proc "contextless" (a: Real, by: int) -> Real {return real(a.u * i64(by), a.v * i64(by), a.k)}

// Is a larger than b?
larger :: proc "contextless" (a, b: Real) -> bool {
	d := plus(a, {-b.u, -b.v, b.k})
	u, v := i128(d.u), i128(d.v)
	if u >= 0 && v >= 0 {return u | v != 0}
	if u <= 0 && v <= 0 {return false}
	return (u * u > 2 * v * v) == (u > 0) // never equal: sqrt 2 is no fraction
}
