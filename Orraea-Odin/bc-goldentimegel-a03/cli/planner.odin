// For comparison only: somebody who sees all roads at once and tries every change. No home does that.
package main

import g "../../bc-goldentimegel-a00/src"

STATIONS :: 8
NODES :: 24 // stations and homes
WORTH :: 64 // one letter late by one tick is as bad as one tube held for so many ticks
Set :: bit_set[0 ..< NODES;u32]
Map :: struct {
	size: g.Size,
	at:   [NODES]i32, // where it stands. Homes that are free: -1
	to:   [NODES]Set,
	most: int, // so many homes there may be
}
Wish :: struct {from, to: int, rate: int} // letters in 1,024 ticks

apart :: #force_inline proc "contextless" (m: ^Map, a, b: int) -> int { return g.apart(m.size, int(m.at[a]), int(m.at[b])) }
join :: proc "contextless" (m: ^Map, a, b: int) { if a != b { m.to[a] += {b}; m.to[b] += {a} } }
part :: proc "contextless" (m: ^Map, a, b: int) { m.to[a] -= {b}; m.to[b] -= {a} }
@(private)
mid :: #force_inline proc "contextless" (a, b, c: int) -> int { return max(min(a, b), min(max(a, b), c)) }
@(private)
middle :: proc "contextless" (m: ^Map, a, b, c: int) -> i32 { // the place where the ways between three part
	z := m.size; s := z.side - 1
	x := mid(int(m.at[a]) & s, int(m.at[b]) & s, int(m.at[c]) & s)
	y := mid(int(m.at[a]) >> z.k, int(m.at[b]) >> z.k, int(m.at[c]) >> z.k)
	return i32(y << z.k | x)
}
@(private)
count :: proc "contextless" (s: Set) -> int { return card(s) }

// How far from everybody to `goal` on the roads of the map. UNHEARD: no road leads there
UNHEARD :: 1 << 20
far_from :: proc "contextless" (m: ^Map, goal: int) -> (far: [NODES]int) {
	for &f in far { f = UNHEARD }
	far[goal] = 0
	done: Set
	for {
		n := -1
		for f, i in far { if i not_in done && f < UNHEARD && (n < 0 || f < far[n]) { n = i } }
		if n < 0 { return }
		done += {n}
		for i in m.to[n] { far[i] = min(far[i], far[n] + apart(m, n, i)) }
	}
}
road_length :: proc "contextless" (m: ^Map) -> (sum: int) { for s, a in m.to { for b in s { if b > a { sum += apart(m, a, b) } } }; return }
// What the map costs: tubes held, and letters that are late. Who has no road wades, three ticks for a place.
price :: proc "contextless" (m: ^Map, wishes: []Wish) -> (sum: int) {
	sum = road_length(m) << 10
	for w in wishes { far := far_from(m, w.to); d := apart(m, w.from, w.to); sum += (min(far[w.from], 3 * d) - d) * w.rate * WORTH }
	return
}
// Roads that no wish goes along are let go. Homes that are no crossroads any more retire.
tidy :: proc "contextless" (m: ^Map, wishes: []Wish) {
	used: [NODES]Set
	for w in wishes {
		far := far_from(m, w.to)
		if far[w.from] >= 3 * apart(m, w.from, w.to) && w.from != w.to { continue }
		for p := w.from; p != w.to; { q := -1; for i in m.to[p] { if far[i] + apart(m, p, i) == far[p] && (q < 0 || far[i] < far[q]) { q = i } }; if q < 0 || far[q] >= far[p] && q != w.to { break }; used[p] += {q}; used[q] += {p}; p = q }
	}
	m.to = used
	retire(m)
}
@(private)
retire :: proc "contextless" (m: ^Map) {
	for again := true; again; {
		again = false
		for h in STATIONS ..< NODES {
			if m.at[h] < 0 { continue }
			same := -1
			for i in 0 ..< NODES { if i != h && m.at[i] == m.at[h] && (i < STATIONS || i < h) { same = i; break } } // two that stand at the same place are one
			if same < 0 && count(m.to[h]) > 2 { continue }
			mine := m.to[h]
			for i in mine { part(m, h, i) }
			if same >= 0 { for i in mine { join(m, same, i) } } else if count(mine) == 2 { a := -1; for i in mine { if a < 0 { a = i } else { join(m, a, i) } } }
			m.at[h] = -1
			again = true
		}
	}
}
// One round of arranging. false: everybody is content
arrange :: proc "contextless" (m: ^Map, wishes: []Wish) -> (moved: bool) {
	// who walks?
	for h in STATIONS ..< NODES {
		if m.at[h] < 0 { continue }
		best, least := m.at[h], pulled(m, h)
		here := m.at[h]
		for a in m.to[h] { for b in m.to[h] { z := m.size; m.at[h] = m.at[a] & i32(z.side - 1) | m.at[b] &~ i32(z.side - 1); if int(m.at[h]) < z.n { if p := pulled(m, h); p < least { best, least = m.at[h], p } } } }
		m.at[h] = best
		moved ||= best != here
	}
	retire(m)
	// who is born? The fork that saves most
	free, born := -1, 0
	for h in STATIONS ..< NODES { if m.at[h] < 0 { free = h } else { born += 1 } }
	save, fv, fa, fb := 0, -1, -1, -1
	was := price(m, wishes)
	for v in 0 ..< NODES { for a in m.to[v] { for b in m.to[v] {
		if b <= a { continue }
		p := middle(m, v, a, b)
		if g.apart(m.size, int(m.at[v]), int(p)) == 0 || int(p) >= m.size.n { continue }
		try := m^
		if fork(&try, v, a, b, p, free if born < m.most else -1) { if s := was - price(&try, wishes); s > save { save, fv, fa, fb = s, v, a, b } }
	} } }
	if save > 1024 { fork(m, fv, fa, fb, middle(m, fv, fa, fb), free if born < m.most else -1); retire(m); moved = true }
	return
}
@(private)
fork :: proc "contextless" (m: ^Map, v, a, b: int, p: i32, free: int) -> bool {
	if p == m.at[a] { part(m, v, b); join(m, a, b); return true }
	if p == m.at[b] { part(m, v, a); join(m, a, b); return true }
	if free < 0 { return false }
	m.at[free], m.to[free] = p, {}
	part(m, v, a); part(m, v, b)
	join(m, free, v); join(m, free, a); join(m, free, b)
	return true
}
@(private)
pulled :: proc "contextless" (m: ^Map, h: int) -> (sum: int) { for i in m.to[h] { sum += apart(m, h, i) }; return }
// A wish without a road gets one of its own. The others will soon make it share.
ask_for :: proc "contextless" (m: ^Map, w: Wish) { join(m, w.from, w.to) }
// Which road could go? The one whose loss makes everything cheapest, if any does. -1: none
let_go :: proc "contextless" (m: ^Map, wishes: []Wish) -> (a, b: int, gain: int) {
	a, b = -1, -1
	was := price(m, wishes)
	for x in 0 ..< NODES { for y in m.to[x] { if y > x { try := m^; part(&try, x, y); if s := was - price(&try, wishes); s > gain { a, b, gain = x, y, s } } } }
	return
}
