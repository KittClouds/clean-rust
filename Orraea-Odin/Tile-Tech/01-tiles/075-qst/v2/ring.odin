package qst_v2

import qst "../src"
import "core:simd"

// The FEISTEL step without its growth wall: amplitudes are Gaussian integers modulo P = 2^61 - 1. P leaves remainder 3
// on division by 4, so these numbers form a field and every step can be undone. Dividing by 4 modulo P rotates 61 bits by
// two, so the transform keeps its scale and the norm modulo P never changes. The price: residues have no size, so there
// is no Born rule and no largest lane.
P :: u64(1 << 61 - 1)

Ring :: struct {
	re, im: [qst.N]u64, // each below P
}

@(private)
add :: #force_inline proc "contextless" (a, b: u64) -> u64 {
	s := a + b
	return s - (P & -u64(s >= P))
}

@(private)
sub :: #force_inline proc "contextless" (a, b: u64) -> u64 { return a - b + (P & -u64(a < b)) }

mul :: proc "contextless" (a, b: u64) -> u64 {
	t := u128(a) * u128(b)
	return add(u64(t) & P, u64(t >> 61))
}

// a / 2^s, for s in 1 ..= 60
halve :: #force_inline proc "contextless" (a: u64, s: uint) -> u64 { return a >> s | (a << (61 - s)) & P }

ring_from :: proc "contextless" (re, im: ^qst.Lanes) -> (r: Ring) {
	for i in 0 ..< qst.N {
		r.re[i] = u64(re[i]) if re[i] >= 0 else P - u64(-re[i])
		r.im[i] = u64(im[i]) if im[i] >= 0 else P - u64(-im[i])
	}
	return
}

@(private)
Quad :: #simd[4]i64

// Moves any number to the same residue within 2^60 + 4 of zero.
@(private)
center :: #force_inline proc "contextless" (x: Quad) -> Quad {
	q := simd.shr(x + Quad(1 << 60), Shift(61))
	return x - simd.shl(q, Shift(61)) + q
}

@(private)
Shift :: #simd[4]u64

// Two stages grow a number at most fourfold, so centring before each pair keeps everything within 2^63.
@(private)
transform :: proc "contextless" (v: ^[qst.N]u64) {
	SIGN_1 :: Quad{0, -1, 0, -1}
	SIGN_2 :: Quad{0, 0, -1, -1}
	q := transmute([4]Quad)v^
	for &x in q { x = center(x) }
	q = {q[0] + q[2], q[1] + q[3], q[0] - q[2], q[1] - q[3]}
	q = {q[0] + q[1], q[0] - q[1], q[2] + q[3], q[2] - q[3]}
	for &x in q {
		x = center(x)
		x = simd.shuffle(x, x, 0, 0, 2, 2) + ((simd.shuffle(x, x, 1, 1, 3, 3) ~ SIGN_1) - SIGN_1)
		x = simd.shuffle(x, x, 0, 1, 0, 1) + ((simd.shuffle(x, x, 2, 3, 2, 3) ~ SIGN_2) - SIGN_2)
		x = center(x)
		x += Quad(P) & simd.shr(x, Shift(63)) // now 0 <= x < P
		x = simd.shr(x, Shift(2)) | (simd.shl(x, Shift(59)) & Quad(P)) // a quarter
	}
	v^ = transmute([qst.N]u64)q
}

@(private)
kick :: proc "contextless" (r: ^Ring, mask: u16, quarter_turns: u32) {
	turns := quarter_turns & 3
	for i in 0 ..< uint(qst.N) {
		if mask >> i & 1 == 0 { continue }
		a, b := r.re[i], r.im[i]
		switch turns {
		case 1:
			r.re[i], r.im[i] = sub(0, b), a
		case 2:
			r.re[i], r.im[i] = sub(0, a), sub(0, b)
		case 3:
			r.re[i], r.im[i] = b, sub(0, a)
		}
	}
}

ring_step :: proc "contextless" (r: ^Ring, mask: u16, quarter_turns: u32) {
	kick(r, mask, quarter_turns)
	transform(&r.re)
	transform(&r.im)
	from := r^
	for to, i in qst.FEISTEL16_FWD { r.re[to & 15], r.im[to & 15] = from.re[i], from.im[i] }
}

ring_unstep :: proc "contextless" (r: ^Ring, mask: u16, quarter_turns: u32) {
	from := r^
	for to, i in qst.FEISTEL16_INV { r.re[to & 15], r.im[to & 15] = from.re[i], from.im[i] }
	transform(&r.re)
	transform(&r.im)
	kick(r, mask, -quarter_turns)
}

ring_norm :: proc "contextless" (r: ^Ring) -> (n: u64) {
	for i in 0 ..< qst.N { n = add(n, add(mul(r.re[i], r.re[i]), mul(r.im[i], r.im[i]))) }
	return
}
