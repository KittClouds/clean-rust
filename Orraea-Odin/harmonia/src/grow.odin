package harmonia

// Growing: remember the last stretch of wires, rehearse shapes on a second copy of the neighbour, grow one organ at a time,
// and only if it clearly feels better. If nothing does, rest.

RECORD :: 512
BLOCK :: 16 // ticks next to each other resemble each other; they are judged in blocks
BLOCKS :: RECORD / BLOCK
AHEAD :: #config(AHEAD, 4) // so many later moments are listened to
HEARD :: #config(HEARD, 10) // a voice that chimes less than one part in so many is not heard at all
CLEARLY :: #config(CLEARLY, 9) // a gain must be larger than the square root of this many times its own spread

Lead :: enum u8 {
	FEELING, // Harmonia: does the world, next time, sound like what you said?
	PLEASURE, // the flatterer: do you sound like what I just told you?
	TRUTH, // a cheat, for scale
}

Record :: struct {
	x:     [RECORD]u64,
	truth: [RECORD]u16, // read by the cheat only
	usual: [WIRES]i32, // how often each wire is lit, less how often it is dark
}
Mood :: struct {
	block: [BLOCKS]i64,
	most:  i64, // what they would add up to if the voice always chimed with every wire
}

know_usual :: proc "contextless" (r: ^Record) {
	r.usual = -RECORD
	for x in r.x { for &u, i in r.usual { u += i32(x >> uint(i) & 1) * 2 } }
}

// How a voice chimes with the wires of one moment, more than with the usual state of the wires. Without this, a neighbour that
// always says the same would sound right in a world that is mostly dark.
@(private)
chime_beyond_usual :: proc "contextless" (r: ^Record, turn, wires, usual: int, voice: u64, at: int) -> int {
	return chime(voice, turn_back(r.x[at], turn, wires), wires) * RECORD - usual
}
@(private)
chime_with_usual :: proc "contextless" (r: ^Record, turn, wires: int, voice: u64) -> (sum: int) {
	plugged := turn_back(voice, wires - turn, wires) if turn > 0 else voice // as the wires come in
	for u, i in r.usual[:wires] { sum += int(u) * (int(plugged >> uint(i) & 1) * 2 - 1) }
	return
}

// Plays the record to a neighbour that has just woken up. The neighbour we live with is not involved.
rehearse :: proc "contextless" (s: Shape, spare: ^Neighbour, r: ^Record, lead: Lead, mood: ^Mood) -> (b: Body) {
	spare.wake(spare.inside)
	b = body_start()
	mood^ = {}
	usual, last := 0, u64(0)
	for x, t in r.x {
		slot := b.slot
		word, gave := together(s, &b, spare, x)
		if word == NOBODY { continue }
		v := 0
		switch lead {
		case .FEELING: // the next few times this speaker speaks
			voice := b.voice[slot]
			if voice != last || t == 0 { last, usual = voice, chime_with_usual(r, int(s.turn), spare.wires, voice) }
			for i := t + int(s.beat); i < min(RECORD, t + AHEAD * int(s.beat) + 1); i += int(s.beat) {
				v += chime_beyond_usual(r, int(s.turn), spare.wires, usual, voice, i)
			}
		case .PLEASURE: v = chime(b.voice[slot], gave, spare.wires)
		case .TRUTH: v = int(word == r.truth[t])
		}
		mood.block[t / BLOCK] += i64(v)
	}
	switch lead {
	case .FEELING: mood.most = RECORD * RECORD * i64(spare.wires * AHEAD)
	case .PLEASURE: mood.most = i64(RECORD * spare.wires)
	case .TRUTH: mood.most = RECORD
	}
	return
}

// The gain in feeling, or 0 if it is not a clear one. Less bad is not good: a voice nobody hears is no gain.
@(private)
better :: proc "contextless" (new, old: ^Mood) -> (gain: i64) {
	sum, squares, own: i64
	for v, i in new.block {
		own += v
		d := v - old.block[i]
		sum += d
		squares += d * d
	}
	if own * HEARD < new.most || sum <= 0 || sum * sum <= CLEARLY * squares { return 0 }
	return sum
}

// All shapes that differ from s in one organ, or in memory and drum.
@(private)
next_shape :: proc "contextless" (s: Shape, wires, i: int) -> (n: Shape, ok: bool) {
	n = s
	k := i
	if k == 0 { n.mend = !s.mend; return n, true }
	k -= 1
	if k < (MEMORIES + 1) * BEATS { // a drum is no use without a memory, so these two may grow together
		n.memory, n.beat = u8(k / BEATS), u8(k % BEATS + 1)
		return n, true
	}
	k -= (MEMORIES + 1) * BEATS
	if k <= PATIENCES { n.patience = u8(k); return n, true }
	k -= PATIENCES + 1
	if k <= ECHOES { n.echo = u8(k); return n, true }
	k -= ECHOES + 1
	if k < wires { n.turn = u8(k); return n, true }
	return s, false
}

// From rest, always the organ that helps most. Ends when nothing clearly helps any more.
grow :: proc "contextless" (spare: ^Neighbour, r: ^Record, lead := Lead.FEELING) -> (best: Shape, b: Body) {
	best = REST
	mood, m: Mood
	know_usual(r)
	b = rehearse(best, spare, r, lead, &mood)
	for _ in 0 ..< 8 { // six organs; two more turns to change one's mind
		top, base := i64(0), best
		base_mood := mood
		for i := 0;; i += 1 {
			s := next_shape(base, spare.wires, i) or_break
			if s == base { continue }
			c := rehearse(s, spare, r, lead, &m)
			if g := better(&m, &base_mood); g > top { top, best, mood, b = g, s, m, c }
		}
		if top == 0 { break }
	}
	return
}

// Harmonia at home: it lives beside one neighbour, and every RECORD ticks it feels again who it should be.
Harmonia :: struct {
	shape:  Shape,
	body:   Body,
	lead:   Lead,
	at:     int, // ticks in the record
	record: Record,
	grown:  int,
}

harmonia_start :: proc "contextless" (h: ^Harmonia, lead := Lead.FEELING) {
	h.shape, h.body, h.lead, h.at, h.grown = REST, body_start(), lead, 0, 0
}

live :: proc "contextless" (h: ^Harmonia, n, spare: ^Neighbour, x: u64, truth := NOBODY) -> (word: u16) {
	if h.at == RECORD {
		h.shape, h.body = grow(spare, &h.record, h.lead)
		h.at = 0
		h.grown += 1
	}
	h.record.x[h.at], h.record.truth[h.at] = x, truth
	h.at += 1
	word, _ = together(h.shape, &h.body, n, x)
	return
}
