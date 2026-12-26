// Exploration, floating point: averaging window, threshold scale and cap for signs, on tuning streams.
package main
import "core:fmt"
import "core:math"
import "core:math/bits"
import "core:sync"
import "core:thread"
import "core:slice"
Rng :: struct { s: u64 }
nx :: proc(r: ^Rng) -> u64 { r.s += 0x9E37_79B9_7F4A_7C15; z := r.s; z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9; z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB; return z ~ (z >> 31) }
below :: proc(r: ^Rng, n: int) -> int { return int(u128(nx(r)) * u128(n) >> 64) }
EP :: 100
LV := [10]int{0, 5, 10, 15, 20, 25, 30, 35, 40, 45}
Stream :: struct { c: [EP * 200][]i32, key: [EP * 200]int }
gen :: proc(K, dwell, pct: int, seed: u64) -> ^Stream {
	s := new(Stream); r := Rng{seed}; mem := make([]i32, EP * 200 * K)
	key, pol := 0, i32(1)
	for t in 0 ..< EP * 200 { v := mem[t * K:][:K]
		if t % 200 == 0 { key = 0 }
		if t % 200 % dwell == 0 { o := key; for key == o || key == 0 { key = below(&r, K) }; pol = -1 if below(&r, 2) == 1 else 1 }
		for i in 0 ..< K { v[i] = pol * (1 - 2 * i32(bits.count_ones(uint(i & key)) & 1)); if below(&r, 100) < pct { v[i] = -v[i] } }
		for h := 1; h < K; h <<= 1 { for i := 0; i < K; i += 2 * h { for j in i ..< i + h { v[j], v[j + h] = v[j] + v[j + h], v[j] - v[j + h] } } }
		s.c[t] = v; s.key[t] = key }
	return s
}
P :: struct { win: uint, mode: int, A: f64, start: f64, cap: f64 }
run :: proc(K: int, s: ^Stream, p: P) -> (hits, skips: int) {
	C: [65]i32; for &c, i in C { q := clamp((f64(i) + .5) / 128, .004, .497); c = i32(min(p.cap, p.A / (0.5 * math.ln((1 - q) / q)))) }
	e: [512]i32; pol: i32; ans: int; lev: i32; seen: i32
	for t in 0 ..< EP * 200 { c := s.c[t]
		if t % 200 == 0 { b := 0; for v, i in c { if abs(v) > abs(c[b]) { b = i } }; ans = b if c[b] >= 0 else b + K; for &x in e { x = 0 }; lev = i32(p.start * 65536); seen = 1; hits += int(ans % K == s.key[t]); continue }
		own := c[ans] if ans < K else -c[ans - K]; d := (i32(K) - own) / 2
		top := i32(0); b := 0
		upd :: proc(lev, seen: ^i32, d: i32, K: int, p: P) { w := i32(1) << p.win; x := d * 65536 / i32(K); if p.mode & 1 == 1 && seen^ < w { seen^ += 1; w = seen^ + 3 }; lev^ += (x - lev^) / w }
		if p.mode & 2 == 0 { upd(&lev, &seen, d, K, p) }
		for v, i in c { e[i] = max(0, e[i] + v - own); e[i + K] = max(0, e[i + K] - v - own); }
		for x, i in e[:2 * K] { if x > top { top = x; b = i } }
		skips += int(top == 0)
		need := C[clamp(lev >> 9, 0, 64)]
		if top > need { sh := top - need; for &x in e[:2 * K] { x = max(0, x - sh) }; e[ans] = max(0, need - sh); ans = b; e[b] = 0 }
		if p.mode & 2 == 2 { own = c[ans] if ans < K else -c[ans - K]; upd(&lev, &seen, (i32(K) - own) / 2, K, p) }
		hits += int(ans % K == s.key[t])
	}
	return
}
G: struct { K: int, st: [3][10]^Stream, ps: [dynamic]P, sc: []f64, next: int }
main :: proc() {
	for K in ([2]int{16, 64}) {
		G.K = K; for d, i in ([3]int{20, 50, 200}) { for l, j in LV { G.st[i][j] = gen(K, d, l, u64(5_000_000 + K * 10000 + d * 100 + l)) } }
		clear(&G.ps)
		for w in ([4]uint{4, 5, 6, 7}) { for m in 0 ..< 4 { for A in ([6]f64{4, 5, 6, 7, 8, 10}) { for st in ([2]f64{.15, .3}) { for cap in ([3]f64{40, 64, 100}) { append(&G.ps, P{w, m, A, st, cap}) } } } } }
		G.sc = make([]f64, len(G.ps)); G.next = 0
		ts: [10]^thread.Thread
		for &t in ts { t = thread.create_and_start(proc() { for { i := sync.atomic_add(&G.next, 1); if i >= len(G.ps) { break }; for d in 0 ..< 3 { for l in 0 ..< 10 { h, _ := run(G.K, G.st[d][l], G.ps[i]); G.sc[i] += f64(h) } } } }) }
		for t in ts { thread.join(t) }
		idx := make([]int, len(G.ps)); for &x, i in idx { x = i }
		slice.sort_by(idx, proc(a, b: int) -> bool { return G.sc[a] > G.sc[b] })
		for i in idx[:12] { fmt.printf("K%d %v %.3f\n", K, G.ps[i], G.sc[i] * 100 / (30 * EP * 200)) }
		for w in ([4]uint{4, 5, 6, 7}) { for m in 0 ..< 4 { for i in idx { if G.ps[i].win == w && G.ps[i].mode == m { fmt.printf("w%d m%d %.3f  ", w, m, G.sc[i] * 100 / (30 * EP * 200)); break } } }; fmt.println() }
		for d in 0 ..< 3 { for l in 0 ..< 10 { h, s := run(K, G.st[d][l], G.ps[idx[0]]); best := 0; for A in ([12]f64{0,1,2,3,4,5,6,7,8,9,10,11}) { ca := [12]f64{4,6,8,10,12,14,16,20,28,34,50,64}; cc := ca[int(A)]; q := P{4, 0, 1e9, 0, cc}; x, _ := run(K, G.st[d][l], q); best = max(best, x) }; fmt.printf("%.2f/%.2f(%d) ", f64(h) / 200, f64(best) / 200, s / EP) }; fmt.println() }
	}
}
