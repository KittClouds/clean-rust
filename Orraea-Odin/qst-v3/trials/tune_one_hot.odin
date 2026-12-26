// Exploration, floating point: the same for single targets.
package main
import "core:fmt"
import "core:math"
import "core:slice"
Rng :: struct { s: u64 }
nx :: proc(r: ^Rng) -> u64 { r.s += 0x9E37_79B9_7F4A_7C15; z := r.s; z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9; z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB; return z ~ (z >> 31) }
below :: proc(r: ^Rng, n: int) -> int { return int(u128(nx(r)) * u128(n) >> 64) }
EP :: 300
LV := [10]int{0, 5, 10, 15, 20, 25, 30, 35, 40, 45}
Stream :: struct { seen, key: [EP * 200]int }
P :: struct { win: i32, mode: int, A: f64, start: f64 }
run :: proc(s: ^Stream, p: P, fixed: i32 = 0) -> (hits: int) {
	W: [65]i32; for &w, i in W { q := clamp((f64(i) + .5) / 64, .004, .93); w = max(1, i32(64 * math.ln((1 - q) * 15 / q) / p.A)) }
	e: [16]i32; ans := 0; lev, seen: i32
	for t in 0 ..< EP * 200 { k := s.seen[t]
		if t % 200 == 0 { ans = k; e = 0; lev = i32(p.start * 65536); seen = 1; hits += int(k == s.key[t]); continue }
		w := p.win; if p.mode & 1 == 1 && seen < w { seen += 1; w = seen + 3 }
		if p.mode & 2 == 0 { lev += ((0 if k == ans else 65536) - lev) / w }
		g := fixed if fixed != 0 else W[clamp(lev >> 10, 0, 64)]
		if k == ans { for &x in e { x = max(0, x - g) } } else { e[k] += g; if e[k] > 64 { sh := e[k] - 64; for &x in e { x = max(0, x - sh) }; e[ans] = max(0, 64 - sh); ans = k; e[k] = 0 } }
		if p.mode & 2 == 2 { lev += ((0 if k == ans else 65536) - lev) / w }
		hits += int(ans == s.key[t])
	}
	return
}
main :: proc() {
	st: [3][10]^Stream; ds := [3]int{20, 50, 200}
	for d, i in ds { for l, j in LV { s := new(Stream); r := Rng{u64(6_000_000 + d * 100 + l)}; key := 0
		for t in 0 ..< EP * 200 { if t % 200 % d == 0 { o := key if t % 200 != 0 else -1; key = below(&r, 16); for key == o { key = below(&r, 16) } }
			s.key[t] = key; s.seen[t] = key; if below(&r, 100) < l { s.seen[t] = (key + 1 + below(&r, 15)) & 15 } }; st[i][j] = s } }
	R :: struct { p: P, s: f64 }; rs: [dynamic]R
	for w in ([5]i32{8, 16, 32, 64, 128}) { for m in 0 ..< 4 { for A in ([8]f64{4, 4.5, 5, 5.5, 6, 6.5, 7, 8}) { for b in ([3]f64{.1, .2, .3}) { p := P{w, m, A, b}; h := 0; for d in 0 ..< 3 { for l in 0 ..< 10 { h += run(st[d][l], p) } }; append(&rs, R{p, f64(h) * 100 / (30 * EP * 200)}) } } } }
	slice.sort_by(rs[:], proc(a, b: R) -> bool { return a.s > b.s }); for r in rs[:10] { fmt.println(r) }
	for d in 0 ..< 3 { fmt.println("dwell", ds[d], " v3 / best fixed / two strikes / clipped / bayes told")
		for l in 0 ..< 10 { s := st[d][l]; best := 0; for g in 5 ..= i32(65) { best = max(best, run(s, P{8, 0, 6, .1}, g)) }
			two, clip, by := 0, 0, 0; ans: int; sus: bit_set[0 ..< 16]; r: [16]i32; q: [16]f64; h := 1 / f64(ds[d]); p := clamp(f64(LV[l]) / 100, .002, .9)
			for t in 0 ..< EP * 200 { k := s.seen[t]; if t % 200 == 0 { ans = k; sus = {}; r = 0; q = 1.0 / 16 } else if k == ans { sus = {} } else if k in sus { ans = k; sus = {} } else { sus += {k} }
				two += int(ans == s.key[t]); for &v, i in r { v = clamp(v + (8 if i == k else 0), 1, 16) - 2 }; b, u := 0, 0; for v, i in r { if v > r[b] { b = i } }; for v in r { u += int(v == r[b]) }; clip += int(b == s.key[t] && u == 1)
				sum := 0.0; for &v, i in q { v = (v * (1 - h) + (1 - v) * h / 15) * ((1 - p) if i == k else p / 15); sum += v }; b = 0; for &v, i in q { v /= sum; if v > q[b] { b = i } }; by += int(b == s.key[t]) }
			fmt.printf("%2d: %.2f / %.2f / %.2f / %.2f / %.2f\n", LV[l], f64(run(s, rs[0].p)) / (2 * EP), f64(best) / (2 * EP), f64(two) / (2 * EP), f64(clip) / (2 * EP), f64(by) / (2 * EP)) } }
}
