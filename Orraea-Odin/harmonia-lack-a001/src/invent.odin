package harmonia_lack

import ha "../../harmonia/src"

// A new organ from small parts: a pair of glasses in front of her ears, made of at most two pieces. It is a guess until fresh
// ticks of the real world, which had no part in finding it, say that the neighbour is understood better with it.

Piece_Kind :: enum u8 {
	SWAP, // wire i takes the place of wire i xor a
	OTHER_END, // from the other end
	OVER_THEN, // everything turned over on every a-th tick, the b-th of them
	OVER_THERE, // every other wire, pair, four ... turned over
	WAIT, // every other wire, pair, four ... is held back a ticks
	APART, // every wire less the one before (a = 0) or after it
	ALONG, // every wire counts along with all before (a = 0) or after it
}
Piece :: struct {
	kind:    Piece_Kind,
	a, b, c: u8,
}
Glasses :: struct {
	piece: [2]Piece,
	n:     int,
}

all_pieces :: proc "contextless" (wires, i: int) -> (p: Piece, ok: bool) {
	k := i
	steps := 0
	for 1 << uint(steps) < wires { steps += 1 }
	if k < steps { return {.SWAP, u8(1 << uint(k)), 0, 0}, true }
	k -= steps
	if k == 0 { return {kind = .OTHER_END}, true }
	k -= 1
	if k < 9 {
		for every in u8(2) ..= 4 { if k < int(every) { return {.OVER_THEN, every, u8(k), 0}, true } else { k -= int(every) } }
	}
	k -= 9
	if k < steps { return {.OVER_THERE, u8(k), 0, 0}, true }
	k -= steps
	if k < steps * 8 { return {.WAIT, u8(1 + k & 3), u8(k >> 3), u8(k >> 2 & 1)}, true }
	k -= steps * 8
	if k < 4 { return {.APART if k < 2 else .ALONG, u8(k & 1), 0, 0}, true }
	return {}, false
}

@(private)
stripes :: proc "contextless" (width: u8) -> u64 { // wires whose number has bit `width` set
	m := u64(0)
	for i in uint(0) ..< 64 { m |= u64(i >> width & 1) << i }
	return m
}

// Looks at a whole stream through one piece. `from` is the tick at which the stream begins.
through :: proc "contextless" (p: Piece, s: ^Stream, wires, from: int) {
	all := ha.low_wires(wires)
	switch p.kind {
	case .SWAP, .OTHER_END:
		for &x in s.x[:s.n] {
			y := u64(0)
			for i in 0 ..< wires {
				at := wires - 1 - i if p.kind == .OTHER_END else i ~ int(p.a)
				y |= (x >> uint(at if at < wires else i) & 1) << uint(i)
			}
			x = y
		}
	case .OVER_THEN: for &x, t in s.x[:s.n] { if (from + t) % int(p.a) == int(p.b) { x = ~x & all } }
	case .OVER_THERE:
		m := stripes(p.a) & all
		for &x in s.x[:s.n] { x ~= m }
	case .WAIT:
		m := stripes(p.b)
		if p.c == 1 { m = ~m }
		for t := s.n - 1; t >= int(p.a); t -= 1 { s.x[t] = s.x[t] &~ m | s.x[t - int(p.a)] & m }
	case .APART: for &x in s.x[:s.n] { x = (x ~ (x << 1 if p.a == 0 else x >> 1)) & all }
	case .ALONG: for &x in s.x[:s.n] {
			for k := uint(1); k < 64; k <<= 1 { x ~= x << k & all if p.a == 0 else x >> k }
		}
	}
}

wear :: proc "contextless" (g: ^Glasses, s: ^Stream, wires, from: int) { for p in g.piece[:g.n] { through(p, s, wires, from) } }

Guess :: struct {
	glasses: Glasses,
	shape:   ha.Shape,
	mood:    ha.Mood,
	sum:     i64,
}
KEEP :: 4
Hunt :: struct {
	record: ha.Record,
	best:   [KEEP]Guess,
	n:      int,
	tried:  int,
}

@(private)
open_record :: proc "contextless" (r: ^ha.Record, s: ^Stream, from: int) {
	for i in 0 ..< ha.RECORD { r.x[i] = s.x[from + i] }
	ha.know_usual(r)
}
@(private)
total :: proc "contextless" (m: ^ha.Mood) -> (sum: i64) { for v in m.block { sum += v }; return }

// Glasses that hold wires back show the world late.
delay_of :: proc "contextless" (g: Glasses) -> (d: int) {
	for p, i in g.piece { if i < g.n && p.kind == .WAIT { d += int(p.a) } }
	return
}

// As the first Harmonia rehearses, but in the world's own time: an answer that comes `late` must fit what the world says after
// the answer was given, which these glasses show only `late` ticks later still.
@(private)
rehearse :: proc "contextless" (s: ha.Shape, spare: ^ha.Neighbour, r: ^ha.Record, late: int, mood: ^ha.Mood) {
	if late == 0 { _ = ha.rehearse(s, spare, r, .FEELING, mood); return }
	spare.wake(spare.inside)
	b := ha.body_start()
	mood^ = {}
	wires, turn, beat := spare.wires, int(s.turn), int(s.beat)
	for x, t in r.x {
		slot := b.slot
		word, _ := ha.together(s, &b, spare, x)
		if word == ha.NOBODY { continue }
		voice, usual, v := b.voice[slot], 0, 0
		plugged := ha.turn_back(voice, wires - turn, wires) if turn > 0 else voice
		for u, i in r.usual[:wires] { usual += int(u) * (int(plugged >> uint(i) & 1) * 2 - 1) }
		for k in 1 ..= ha.AHEAD {
			at := t + late + k * beat
			if at < ha.RECORD { v += ha.chime(voice, ha.turn_back(r.x[at], turn, wires), wires) * ha.RECORD - usual }
		}
		mood.block[t / ha.BLOCK] += i64(v)
	}
}

@(private)
weigh :: proc "contextless" (h: ^Hunt, g: Glasses, shape: ha.Shape, spare: ^ha.Neighbour) {
	new := Guess{glasses = g, shape = shape}
	rehearse(shape, spare, &h.record, delay_of(g), &new.mood)
	new.sum = total(&new.mood)
	h.tried += 1
	at := h.n
	for at > 0 && h.best[at - 1].sum < new.sum { at -= 1 }
	if at >= KEEP { return }
	h.n = min(h.n + 1, KEEP)
	for k := h.n - 1; k > at; k -= 1 { h.best[k] = h.best[k - 1] }
	h.best[at] = new
}

// Stage two: ears together with memory and drum. One without the other may not sound like anything yet.
together_shapes :: proc "contextless" (h: ^Hunt, spare: ^ha.Neighbour) {
	for turn in 0 ..< spare.wires { for memory in u8(2) ..= 4 { for beat in u8(1) ..= ha.BEATS {
		weigh(h, {}, {turn = u8(turn), memory = memory, beat = beat}, spare)
	} } }
}

// What grows behind the best few.
@(private)
finish :: proc "contextless" (s: ^Stream, from: int, spare: ^ha.Neighbour, bed: ^Bed) -> Guess {
	h := &bed.hunt
	first := h.best
	for &f in first[:h.n] {
		bed.glass = s^
		wear(&f.glasses, &bed.glass, spare.wires, 0)
		open_record(&h.record, &bed.glass, from)
		grown, _ := ha.grow(spare, &h.record)
		weigh(h, f.glasses, grown, spare)
	}
	return h.best[0]
}
@(private)
put_on :: proc "contextless" (s: ^Stream, base: Glasses, from: int, spare: ^ha.Neighbour, bed: ^Bed) {
	for i := 0;; i += 1 {
		w := base
		w.piece[w.n] = all_pieces(spare.wires, i) or_break
		w.n += 1
		bed.glass = s^
		wear(&w, &bed.glass, spare.wires, 0)
		open_record(&bed.hunt.record, &bed.glass, from)
		weigh(&bed.hunt, w, ha.REST, spare)
	}
}

// Her best guesses on the ticks heard so far: with two organs at once, and with new pieces as well. `shape` is who she is.
invent :: proc "contextless" (s: ^Stream, shape: ha.Shape, spare: ^ha.Neighbour, bed: ^Bed) -> (pairs, pieces: Guess) {
	h := &bed.hunt
	h.n, h.tried = 0, 0
	from := s.n - ha.RECORD
	open_record(&h.record, s, from)
	weigh(h, {}, shape, spare)
	together_shapes(h, spare)
	pairs = finish(s, from, spare, bed)
	put_on(s, {}, from, spare, bed)
	first := h.best
	for f in first[:h.n] { if f.glasses.n == 1 { put_on(s, f.glasses, from, spare, bed) } }
	pieces = finish(s, from, spare, bed)
	return
}

// Reality decides. Both ways are lived on fresh ticks, side by side on the spare copy; the new one must sound clearly better.
fresh_ticks_agree :: proc "contextless" (s: ^Stream, from: int, old: ha.Shape, g: ^Guess, spare: ^ha.Neighbour, bed: ^Bed) -> bool {
	r := &bed.record
	gain, squares, own: i128
	bed.glass = s^
	wear(&g.glasses, &bed.glass, spare.wires, from)
	for part in 0 ..< s.n / ha.RECORD {
		a, b: ha.Mood
		open_record(r, s, part * ha.RECORD)
		rehearse(old, spare, r, 0, &a)
		open_record(r, &bed.glass, part * ha.RECORD)
		rehearse(g.shape, spare, r, delay_of(g.glasses), &b)
		for v, i in b.block {
			d := i128(v - a.block[i])
			gain, squares, own = gain + d, squares + d * d, own + i128(v)
		}
	}
	most := i128(ha.RECORD * ha.RECORD * spare.wires * ha.AHEAD * (s.n / ha.RECORD))
	return own * ha.HEARD >= most && gain > 0 && gain * gain > ha.CLEARLY * squares
}
