// Exploration, floating point: V2, simple counters and a decoder that is told the noise and the rate of change.
package main
import "core:fmt"
import "core:math"
import "core:math/bits"
import "core:thread"
Rng :: struct { s: u64 }
nx :: proc(r: ^Rng) -> u64 { r.s += 0x9E37_79B9_7F4A_7C15; z := r.s; z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9; z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB; return z ~ (z >> 31) }
below :: proc(r: ^Rng, n: int) -> int { return int(u128(nx(r)) * u128(n) >> 64) }
K :: 16
row :: proc(c: ^[K]i32, key: int, pol: i32, r: ^Rng, pct: int) { // fills correlations
	v: [K]i32
	for i in 0 ..< K { v[i] = pol * (1 - 2 * i32(bits.count_ones(uint(i & key)) & 1)); if below(r, 100) < pct { v[i] = -v[i] } }
	for h := 1; h < K; h <<= 1 { for i := 0; i < K; i += 2 * h { for j in i ..< i + h { v[j], v[j + h] = v[j] + v[j + h], v[j] - v[j + h] } } }
	c^ = v
}
NEED := [17]i32{12, 12, 12, 12, 12, 12, 12, 14, 16, 18, 22, 26, 34, 48, 64, 80, 80}
LV := [10]int{0, 5, 10, 15, 20, 25, 30, 35, 40, 45}
CS := [14]i32{4, 6, 8, 10, 12, 14, 16, 20, 24, 28, 34, 40, 50, 64}
EP :: 400
Res :: struct { v2, v2s, nem, fade, bayes, bayes2: int, vit, vit2: [14]int }
Job :: struct { dwell, pct: int, flip: bool, out: Res }
work :: proc(j: ^Job) {
	r := Rng{u64(777 + j.dwell * 1000 + j.pct)}; p := clamp(f64(j.pct) / 100, 0.01, 0.49)
	lam := 0.5 * math.ln((1 - p) / p); h := 1 / f64(j.dwell)
	for _ in 0 ..< EP {
		key, pol := 0, i32(1)
		ans, anss: int; lev, levs: i32; ev, evs: [K]i32
		nr, fd: [K]i32; post: [K]f64 = 1.0 / K; post2: [2 * K]f64 = 0.5 / K
		vit: [14][K]i32; vit2: [14][2 * K]i32
		for t in 0 ..< 200 {
			if t % j.dwell == 0 { o := key; for key == o || key == 0 { key = below(&r, K) }; pol = -1 if j.flip && below(&r, 2) == 1 else 1 }
			c: [K]i32; row(&c, key, pol, &r, j.pct)
			am :: proc(a: []i32) -> int { b := 0; for v, i in a { if v > a[b] { b = i } }; return b }
			amf :: proc(a: []f64) -> int { b := 0; for v, i in a { if v > a[b] { b = i } }; return b }
			step :: proc(c: [K]i32, t: int, ans: ^int, lev: ^i32, ev: ^[K]i32) {
				c := c
				if t == 0 { ans^ = am(c[:]); return }
				own := c[ans^]; d := (K - own) / 2; lev^ += d * 256 - ((lev^ + 8) >> 4)
				for &e, i in ev { e = max(0, e + c[i] - own) }
				b := am(ev[:]); if ev[b] >= NEED[min(lev^ >> 11, 16)] { ans^ = b; ev^ = 0 }
			}
			ab: [K]i32; for v, i in c { ab[i] = abs(v) }
			step(ab, t, &ans, &lev, &ev); j.out.v2 += int(ans == key)
			step(c, t, &anss, &levs, &evs); j.out.v2s += int(anss == key)
			for &v, i in nr { v = c[i] / 2 + clamp(v - 1, -8, 7) }
			b := am(nr[:]); u := 0; for v in nr { u += int(v == nr[b]) }; j.out.nem += int(b == key && u == 1)
			for &v, i in fd { v += c[i] * 16 - (v >> 3) }; j.out.fade += int(am(fd[:]) == key)
			sum := 0.0
			for &q, i in post { q = (q * (1 - h) + (1 - q) * h / (K - 1)) * math.exp(lam * f64(c[i])); sum += q }
			for &q in post { q /= sum }; j.out.bayes += int(amf(post[:]) == key)
			sum = 0
			for &q, i in post2 { q = (q * (1 - h) + (1 - q) * h / (2 * K - 1)) * math.exp(lam * f64(c[i] if i < K else -c[i - K])); sum += q }
			for &q in post2 { q /= sum }; j.out.bayes2 += int(amf(post2[:]) % K == key)
			for C, n in CS {
				top := vit[n][am(vit[n][:])]; for &v, i in vit[n] { v = max(v, top - C) + c[i] }
				j.out.vit[n] += int(am(vit[n][:]) == key)
				top = vit2[n][am(vit2[n][:])]; for &v, i in vit2[n] { v = max(v, top - C) + (c[i] if i < K else -c[i - K]) }
				j.out.vit2[n] += int(am(vit2[n][:]) % K == key)
			}
		}
	}
}
main :: proc() {
	for flip in ([2]bool{false, true}) { for dwell in ([3]int{20, 50, 200}) {
		js: [10]Job; ts: [10]^thread.Thread
		for &j, i in js { j = {dwell = dwell, pct = LV[i], flip = flip}; ts[i] = thread.create_and_start_with_poly_data(&j, work) }
		fmt.println("flip", flip, "dwell", dwell, " v2 v2signed nemesis fade8 | bayes bayes2 | best-C signed (C) | best-C either sign (C)")
		for t, i in ts { thread.join(t); o := js[i].out; f :: proc(x: int) -> string { return fmt.tprintf("%6.2f", f64(x) * 100 / (EP * 200)) }
			bs, b2 := 0, 0; for v, n in o.vit { if v > o.vit[bs] { bs = n } }; for v, n in o.vit2 { if v > o.vit2[b2] { b2 = n } }
			fmt.println(LV[i], f(o.v2), f(o.v2s), f(o.nem), f(o.fade), "|", f(o.bayes), f(o.bayes2), "|", f(o.vit[bs]), CS[bs], "|", f(o.vit2[b2]), CS[b2]) }
	} }
}
