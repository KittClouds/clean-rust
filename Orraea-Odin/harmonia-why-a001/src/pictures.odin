package harmonia_why

import tr "../../harmonia-trio-a001/src"
import ha "../../harmonia/src"
import "core:math/bits"

// A faculty for worlds she has no words for. It does not want to know what went wrong. It only notices that the same picture comes back, and
// asks what it was called. Speakers stay with a word for a while, so a clean picture is the majority of one stay.
PICTURES :: 128
SHORTEST :: 3 // ticks: a stay that gives a picture
CLEAR :: 12 // ticks: after so many the majority is right on every wire
Picture :: struct {
	x:     u64,
	ticks: int, // so many of the listened ticks look most like it
	stays: int, // it came back so often
	at:    int, // a moment in the middle of its longest stay
	long:  int,
	word:  u16, // NOBODY: not named yet
}
Pictures :: struct {
	p:     [PICTURES]Picture,
	n:     int,
	near:  int, // a short stay this close to a picture shows that picture
	loose: int, // mean distance of a tick from its picture, in 1/16 wires
}

look :: proc "contextless" (g: ^Pictures, x: ^[tr.LISTEN]u64, wires: int) {
	g^ = {}
	// how far apart are two neighbouring ticks, usually? Most neighbours are the same word.
	count: [65]int
	for t in 1 ..< tr.LISTEN { count[bits.count_ones(x[t] ~ x[t - 1])] += 1 }
	usual, so_far := 0, 0
	for c, d in count { so_far += c; if so_far * 2 >= tr.LISTEN { usual = d; break } }
	far := usual + usual / 2 + 1 // farther than this, twice in a row, is another word
	g.near = max(usual / 2, 0)
	stays: [tr.LISTEN / SHORTEST + 1]Picture
	n, start := 0, 0
	vote: [ha.WIRES]i32
	center := x[0]
	for t in 0 ..= tr.LISTEN {
		if t < tr.LISTEN && (t == tr.LISTEN - 1 || int(bits.count_ones(x[t] ~ center)) <= far || int(bits.count_ones(x[t + 1] ~ center)) <= far) {
			for i in 0 ..< wires { vote[i] += i32(x[t] >> uint(i) & 1) * 2 - 1 }
			center = 0
			for i in 0 ..< wires { if vote[i] > 0 { center |= 1 << uint(i) } }
			continue
		}
		if t - start >= SHORTEST { stays[n] = {x = center, at = start + (t - start) / 2, long = t - start}; n += 1 }
		if t == tr.LISTEN { break }
		start, vote, center = t, {}, x[t]
		for i in 0 ..< wires { vote[i] = i32(x[t] >> uint(i) & 1) * 2 - 1 }
	}
	// The longest stay first: it gives the cleanest picture. Two long stays are the same picture only if they are the same to the wire.
	for long := tr.LISTEN; long >= SHORTEST; long -= 1 { for &p in stays[:n] {
		if p.long != long { continue }
		i, d := nearest(g, p.x)
		if i >= 0 && d <= (0 if long >= CLEAR else g.near) { g.p[i].stays += 1; continue }
		if g.n < PICTURES { p.stays, p.word = 1, ha.NOBODY; g.p[g.n] = p; g.n += 1 }
	} }
	off := 0
	for &p in g.p[:g.n] { p.ticks = 0 }
	for v in x { i, d := nearest(g, v); if i >= 0 { g.p[i].ticks += 1; off += d } }
	g.loose = off * 16 / tr.LISTEN
}
nearest :: #force_inline proc "contextless" (g: ^Pictures, x: u64) -> (at, off: int) {
	at, off = -1, 65
	for p, i in g.p[:g.n] { if d := int(bits.count_ones(p.x ~ x)); d < off { at, off = i, d } }
	return
}
// What an answer names. Later answers win nothing over earlier ones: the first name stays.
name :: proc "contextless" (g: ^Pictures, x: u64, word: u16) {
	i, _ := nearest(g, x)
	if i >= 0 && g.p[i].word == ha.NOBODY { g.p[i].word = word }
}
// The biggest picture without a name, and how many of 1,024 ticks its name would be good for.
unnamed :: proc "contextless" (g: ^Pictures) -> (best, ticks: int) {
	best = -1
	for p, i in g.p[:g.n] { if p.word == ha.NOBODY && p.ticks > ticks { best, ticks = i, p.ticks } }
	return
}
// How many of the listened ticks belong to pictures that came back?
returning :: proc "contextless" (g: ^Pictures) -> (ticks: int) { for p in g.p[:g.n] { if p.stays > 1 { ticks += p.ticks } }; return }
named :: proc "contextless" (g: ^Pictures) -> (ticks: int) { for p in g.p[:g.n] { if p.word != ha.NOBODY { ticks += p.ticks } }; return }
