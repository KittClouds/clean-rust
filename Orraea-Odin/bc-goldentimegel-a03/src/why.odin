// Why's mind in the gel. Every station asks itself whose hand it should hold, if any, and knows why.
// The five reasons are those of harmonia-why-a001, with the signs a station has: the letters it writes and gets, and what the others tell it when it asks
// how far they are from everybody over the hands already held.
package homes

Reason :: enum u8 {
	SURE, // one partner is worth a road of its own. The homes will zip it together with others
	NOTHING_LEFT, // without any road of its own the letters go straight already
	NOT_WORTH_IT, // there is somebody it writes to again and again, but a road would cost more than wading
	NO_WORDS, // it hardly writes to anybody twice, and no hand is worth holding
	NEEDS_A_FRIEND, // it holds on to somebody who leads to others, or uses the roads of others with a detour
}
WORTH :: 64 // a letter one tick late is as bad as a tube held for so many ticks
EVERY :: 5 // a station writes every 2^EVERY ticks
LETTER :: 256 // so much is one letter in that time

@(private)
late :: #force_inline proc "contextless" (w: ^Web, i, j, way, rate: int) -> int { least := apart(w, i, j); return (min(way, 3 * least) - least) * rate }
// `rate`: letters from and to everybody, LETTER for one in 2^EVERY ticks. Station i holds thread i.
decide :: proc "contextless" (w: ^Web, i: int, rate: ^[STATIONS]int, thinks := true) -> (r: Reason, changed: bool) {
	UNIT :: 13 - 6 // LETTER * 2^EVERY / WORTH = 2^UNIT
	t := &w.thread[i]
	was := t^
	top, sum := 0, 0
	for x, j in rate { sum += x; if x > rate[top] { top = j } }
	if !thinks { // a control: it holds the hand of whom it writes to most, whatever that costs
		if t.n > 1 && int(t.by[t.n - 1]) == top || rate[top] == 0 { return .SURE, false }
		t.n, t.by[0], t.by[1] = 2, u8(i), u8(top)
		return .SURE, true
	}
	far: [STATIONS][NODES]int
	back: [NODES]u8
	own: int
	for x in 0 ..< STATIONS { b: [NODES]u8; o: int; far[x], b, o = ask_round(w, x, i); if x == i { back, own = b, o } }
	none, keep := 0, 0
	for x, j in rate { if j != i { none += late(w, i, j, far[i][j], x) } }
	best, least := -1, none
	for x in 0 ..< STATIONS {
		if x == i { continue }
		d := apart(w, i, x)
		cost := d << UNIT
		for y, j in rate { if j != i { cost += late(w, i, j, min(far[i][j], d + far[x][j]), y) } }
		if cost < least { best, least = x, cost }
	}
	if t.n > 1 && int(t.by[0]) == i { // its own road goes when another way is better by an eighth of what the road costs
		with, _, _ := ask_round(w, i, -1)
		keep = (own - own >> 3) << UNIT
		for x, j in rate { if j != i { keep += late(w, i, j, with[j], x) } }
		if own > 0 && keep <= least { return .SURE if int(t.by[t.n - 1]) == top else .NEEDS_A_FRIEND, false }
	}
	t.n = 0
	if best >= 0 {
		t.n, t.by[0], t.by[1] = 2, u8(i), u8(best)
		r = .SURE if best == top else .NEEDS_A_FRIEND
	} else if far[i][top] < 3 * apart(w, i, top) { // others hold the road. It holds on to it too
		r = .NOTHING_LEFT if far[i][top] == apart(w, i, top) else .NEEDS_A_FRIEND
		n := 1
		for p := top; p != i; p = int(back[p]) { n += 1 }
		if n <= LONG && rate[top] > 0 { t.n = n; for p := top;; p = int(back[p]) { n -= 1; t.by[n] = u8(p); if n == 0 { break } } }
	} else { r = .NO_WORDS if rate[top] * 3 < sum else .NOT_WORTH_IT }
	changed = t.n != was.n
	for k in 0 ..< t.n { changed ||= t.by[k] != was.by[k] }
	return
}
