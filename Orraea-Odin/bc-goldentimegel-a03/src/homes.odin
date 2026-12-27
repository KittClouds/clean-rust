// Mobile homes. Threads run from station to station and through homes. A home knows whose hands it holds and in which direction they are, no more:
//
//   born      where two threads leave a station or a home on the same side, a home is born there and holds both: they share the way
//   walks     one place at a time, to the side where more than half of its hands are
//   marries   two homes that meet become one
//   retires   a home with two hands or fewer is no crossroads, and is free to become a home elsewhere
//
// No step makes all roads together longer, see README. The letters never ask a home: they follow the scent through the goo and take a road where there
// is one. If all homes are wrong they still arrive.
package homes

import g "../../bc-goldentimegel-a00/src"

STATIONS :: 8
NODES :: 24 // stations and homes
THREADS :: STATIONS // one each
LONG :: 14 // nodes on a thread
Set :: bit_set[0 ..< NODES;u32]
Thread :: struct {n: int, by: [LONG]u8} // from its first station to its last. n = 0: not there
Web :: struct {
	size:   g.Size,
	at:     [NODES]i32, // where it stands; -1: not born
	thread: [THREADS]Thread,
	spread: bool, // a control: homes stand where chance has put them, and never move
	site:   [NODES]i32, // there
	alone:  bool, // a control: nobody is born
}
apart :: #force_inline proc "contextless" (w: ^Web, a, b: int) -> int { return g.apart(w.size, int(w.at[a]), int(w.at[b])) }
hands :: proc "contextless" (w: ^Web) -> (to: [NODES]Set) {
	for t in w.thread { for i in 1 ..< t.n { a, b := int(t.by[i - 1]), int(t.by[i]); to[a] += {b}; to[b] += {a} } }
	return
}
road_length :: proc "contextless" (w: ^Web) -> (sum: int) { for s, a in hands(w) { for b in s { if b > a { sum += apart(w, a, b) } } }; return }
// Put `home` between a and b on every thread that goes from one to the other. false: a thread has no room
@(private)
put_between :: proc "contextless" (w: ^Web, a, b, home: int) -> bool {
	for &t in w.thread { for i := 1; i < t.n; i += 1 {
		if !(int(t.by[i - 1]) == a && int(t.by[i]) == b || int(t.by[i - 1]) == b && int(t.by[i]) == a) { continue }
		if t.n == LONG { return false }
		for j := t.n; j > i; j -= 1 { t.by[j] = t.by[j - 1] }
		t.by[i] = u8(home); t.n += 1; i += 1
	} }
	for &t in w.thread { straighten(&t) }
	return true
}
// Nobody is visited twice.
@(private)
straighten :: proc "contextless" (t: ^Thread) {
	for i := 0; i < t.n; i += 1 { for j := t.n - 1; j > i; j -= 1 { if t.by[i] == t.by[j] { for k in j ..< t.n { t.by[i + k - j] = t.by[k] }; t.n -= j - i; break } } }
}
@(private)
leave :: proc "contextless" (w: ^Web, home: int) {
	for &t in w.thread { n := 0; for i in 0 ..< t.n { if int(t.by[i]) != home { t.by[n] = t.by[i]; n += 1 } }; t.n = n }
	w.at[home] = -1
}
@(private)
marry :: proc "contextless" (w: ^Web, home, other: int) { // home goes over into the other
	for &t in w.thread { for &x in t.by[:t.n] { if int(x) == home { x = u8(other) } }; straighten(&t) }
	w.at[home] = -1
}
@(private)
where_is :: #force_inline proc "contextless" (w: ^Web, i: int) -> (x, y: int) { return int(w.at[i]) & (w.size.side - 1), int(w.at[i]) >> w.size.k }
@(private)
side_step :: #force_inline proc "contextless" (more, less, all: int) -> int { return 1 if 2 * more > all else -1 if 2 * less > all else 0 }

// One turn for everybody: a step at most, a child at most. false: all are content
turn :: proc "contextless" (w: ^Web) -> (busy: bool) {
	for h in STATIONS ..< NODES {
		if w.at[h] < 0 { continue }
		to := hands(w)
		all := card(to[h])
		if all <= 2 { leave(w, h); busy = true; continue }
		x, y := where_is(w, h)
		if !w.spread {
			right, left, down, up: int
			for i in to[h] { u, v := where_is(w, i); right += int(u > x); left += int(u < x); down += int(v > y); up += int(v < y) }
			dx, dy := side_step(right, left, all), side_step(down, up, all)
			if dx != 0 && dy != 0 { if abs(right - left) >= abs(down - up) { dy = 0 } else { dx = 0 } }
			if p := (y + dy) << w.size.k + (x + dx); (dx != 0 || dy != 0) && p < w.size.n { w.at[h] = i32(p); busy = true }
		}
		for i in 0 ..< NODES { if i != h && w.at[i] == w.at[h] { marry(w, h, i); busy = true; break } }
	}
	if w.alone { return }
	for v in 0 ..< NODES { if w.at[v] >= 0 { busy |= share(w, v) } }
	return
}
// Do two of its hands point to the same side? The two that can go together longest get a home between them.
@(private)
share :: proc "contextless" (w: ^Web, v: int) -> bool {
	to := hands(w)[v]
	if w.spread { return share_at_sites(w, v, to) }
	x, y := where_is(w, v)
	most, fa, fb, fx, fy := 1, -1, -1, 0, 0
	for a in to { ax, ay := where_is(w, a); for b in to {
		if b <= a { continue }
		bx, by := where_is(w, b)
		dx := min(ax - x, bx - x) if min(ax, bx) > x else max(ax - x, bx - x) if max(ax, bx) < x else 0
		dy := min(ay - y, by - y) if min(ay, by) > y else max(ay - y, by - y) if max(ay, by) < y else 0
		if s := abs(dx) + abs(dy); s > most { most, fa, fb, fx, fy = s, a, b, dx, dy }
	} }
	if fa < 0 { return false }
	was := w.thread
	p := i32((y + fy) << w.size.k + (x + fx)) // where the two ways part
	if p == w.at[fa] || p == w.at[fb] { // one of them lives on the way to the other
		a, b := fa, fb
		if p != w.at[fa] { a, b = fb, fa }
		if put_between(w, v, b, a) { return true }
		w.thread = was
		return false
	}
	free := -1
	for h in STATIONS ..< NODES { if w.at[h] < 0 { free = h; break } }
	if free < 0 || int(p) >= w.size.n { return false }
	p = i32((y + (0 if fx != 0 else clamp(fy, -1, 1))) << w.size.k + (x + clamp(fx, -1, 1))) // born on the doorstep. It finds the place on its own feet
	if put_between(w, v, fa, free) && put_between(w, v, fb, free) { w.at[free] = p; return true }
	w.thread = was
	return false
}

@(private)
share_at_sites :: proc "contextless" (w: ^Web, v: int, to: Set) -> bool {
	most, fa, fb, fh := 1, -1, -1, -1
	for h in STATIONS ..< NODES {
		if w.at[h] >= 0 { continue }
		w.at[h] = w.site[h]
		for a in to { for b in to { if b > a { if s := apart(w, v, a) + apart(w, v, b) - apart(w, v, h) - apart(w, h, a) - apart(w, h, b); s > most { most, fa, fb, fh = s, a, b, h } } } }
		w.at[h] = -1
	}
	if fa < 0 { return false }
	was := w.thread
	if put_between(w, v, fa, fh) && put_between(w, v, fb, fh) { w.at[fh] = w.site[fh]; return true }
	w.thread = was
	return false
}

// How far is it to everybody over the hands that are held? Without those that only thread `but` holds. UNHEARD: not at all
UNHEARD :: 1 << 20
ask_round :: proc "contextless" (w: ^Web, from, but: int) -> (far: [NODES]int, back: [NODES]u8, own: int) {
	to: [NODES]Set
	for &t, k in w.thread { if k != but { for i in 1 ..< t.n { a, b := int(t.by[i - 1]), int(t.by[i]); to[a] += {b}; to[b] += {a} } } }
	if but >= 0 { t := &w.thread[but]; for i in 1 ..< t.n { if int(t.by[i]) not_in to[t.by[i - 1]] { own += apart(w, int(t.by[i - 1]), int(t.by[i])) } } }
	for &f in far { f = UNHEARD }
	far[from], back[from] = 0, u8(from)
	done: Set
	for {
		n := -1
		for f, i in far { if i not_in done && f < UNHEARD && (n < 0 || f < far[n]) { n = i } }
		if n < 0 { return }
		done += {n}
		for i in to[n] { if d := far[n] + apart(w, n, i); d < far[i] { far[i], back[i] = d, u8(n) } }
	}
}
