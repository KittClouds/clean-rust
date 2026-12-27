// harmonia-lack: does Harmonia notice that what she can be is not enough?
// She sees wires, answers and a neighbour's own voice. She is never told whether an answer was right.
package harmonia_lack

import ha "../../harmonia/src"

LISTEN :: 1024 // ticks she listens to before she says anything
BLOCK :: 32
BLOCKS :: LISTEN / BLOCK
LAGS :: 4 // a word is looked for again 1 to 4 ticks later: up to four speakers, or a rhythm
NIGHTS :: #config(NIGHTS, 9) // dreams of plain trouble
MARGIN :: #config(MARGIN, 6) // she must understand less than so many eighths of what she did in every one of them
SPEECH :: #config(SPEECH, 16) // how clearly somebody must be speaking: gain² over spread²

Stream :: struct {
	x: [LISTEN]u64,
	n: int,
}

Verdict :: enum u8 {
	CANNOT_TELL, // nothing steady is being said, so there is nothing to feel
	NOTHING_MISSING, // the neighbour understands as much as plain trouble of this size allows
	SOMETHING_MISSING, // somebody speaks steadily, and the neighbour understands less than plain trouble could explain
}

// What can be seen of the speaker without the neighbour.
Speech :: struct {
	lag:    int, // the word is best found again after so many ticks
	clear:  bool,
	keep:   i64, // of 1024: how much of a word is still there one lag later
	near:   [ha.WIRES]i64, // each wire with itself one lag later, over m²
	lit:    [ha.WIRES]i64, // each wire's mean, of 1024
	far:    i64, // all wires with themselves two lags later
}

@(private)
sign :: #force_inline proc "contextless" (x: u64, i: int) -> i64 { return i64(x >> uint(i) & 1) * 2 - 1 }

// Σ over wires of the covariance with itself `lag` ticks later, times m².
@(private)
steady :: proc "contextless" (s: ^Stream, wires, lag: int, each: ^[ha.WIRES]i64 = nil) -> (sum: i64) {
	m := s.n - lag
	for i in 0 ..< wires {
		both, a, b: i64
		for t in 0 ..< m {
			u, v := sign(s.x[t], i), sign(s.x[t + lag], i)
			both, a, b = both + u * v, a + u, b + v
		}
		c := i64(m) * both - a * b
		if each != nil { each[i] = c }
		sum += c
	}
	return
}

// Is it clear, block by block, that words come back after `lag` ticks?
@(private)
clear_speech :: proc "contextless" (s: ^Stream, wires, lag: int) -> bool {
	mean: [ha.WIRES]i64
	for i in 0 ..< wires { for x in s.x[:s.n] { mean[i] += sign(x, i) } }
	n := i64(s.n)
	sum, squares: i128
	count := 0
	for from := 0; from + BLOCK <= s.n; from += BLOCK {
		v: i64
		for t in from ..< min(from + BLOCK, s.n - lag) { for i in 0 ..< wires {
			v += (sign(s.x[t], i) * n - mean[i]) * (sign(s.x[t + lag], i) * n - mean[i]) / n
		} }
		sum, squares, count = sum + i128(v), squares + i128(v) * i128(v), count + 1
	}
	return sum > 0 && sum * sum > SPEECH * squares
}

hear_speech :: proc "contextless" (s: ^Stream, wires: int) -> (p: Speech) {
	top := i64(0)
	for lag in 1 ..= LAGS {
		c := steady(s, wires, lag)
		if c > top + top / 8 { top, p.lag = c, lag } // the shortest one, if several are as good
	}
	if p.lag == 0 { return }
	m := i64(s.n - p.lag)
	one := steady(s, wires, p.lag, &p.near)
	p.far = steady(s, wires, 2 * p.lag)
	far := i64(s.n - 2 * p.lag)
	p.clear = clear_speech(s, wires, p.lag) && p.far > 0
	if !p.clear { return }
	p.keep = clamp(p.far / far * 1024 / far * m / max(one / m, 1), 128, 1016)
	for i in 0 ..< wires {
		for x in s.x[:s.n] { p.lit[i] += sign(x, i) }
		p.lit[i] = p.lit[i] * 1024 / i64(s.n)
	}
	return
}

// How much of what is said does the neighbour understand? The square of the share, of 1024.
// A wire keeps rho of the word; the word is kept `a` per lag. Answer with next wire: q rho a. Wire with itself two lags later:
// rho² a². So the first squared over the second is q², and neither the noise nor the length of words has to be known.
understood :: proc "contextless" (s: ^Stream, shape: ha.Shape, spare: ^ha.Neighbour, p: ^Speech) -> i64 {
	voice: [LISTEN]u64
	gave: [LISTEN]bool
	b := ha.body_start()
	spare.wake(spare.inside)
	for x, t in s.x[:s.n] {
		slot := b.slot
		word, _ := ha.together(shape, &b, spare, x)
		voice[t], gave[t] = b.voice[slot], word != ha.NOBODY
	}
	m := s.n - p.lag
	total: i64
	for i in 0 ..< spare.wires {
		both, a, c, own: i64
		for t in 0 ..< m {
			w := sign(ha.turn_back(s.x[t + p.lag], int(shape.turn), spare.wires), i)
			c += w
			if !gave[t] { continue }
			v := sign(voice[t], i)
			both, a, own = both + v * w, a + v, own + 1
		}
		cov := i64(m) * both - a * c
		spread := i64(m) * own - a * a
		if spread > i64(m) * i64(m) / 64 { total += cov / 1024 * cov / (spread / 1024) }
	}
	far := s.n - 2 * p.lag
	return total / i64(m) * 1024 / i64(m) * i64(far) / max(p.far / i64(far), 1)
}

root :: proc "contextless" (v: i64) -> (r: i64) {
	for b := i64(1) << 30; b > 0; b >>= 1 { if (r + b) * (r + b) <= v { r += b } }
	return
}

// A dream of plain trouble: the neighbour's own words, kept as long as in the world, on wires that lie as often as in the world,
// each by itself and by chance. Nothing in it has a pattern that Harmonia could not name.
dream_plain :: proc "contextless" (s: ^Stream, spare: ^ha.Neighbour, p: ^Speech, d: ^ha.Dice, truth: ^[LISTEN]u16 = nil) {
	lie: [ha.WIRES]int // of 4096
	stuck, lit: u64
	mean: [ha.WIRES]i64
	for w in 0 ..< spare.words {
		v := spare.say(spare.inside, u16(w))
		for i in 0 ..< spare.wires { mean[i] += sign(v, i) }
	}
	m := i64(LISTEN - p.lag)
	for i in 0 ..< spare.wires {
		if abs(p.lit[i]) > 900 { stuck |= 1 << uint(i); lit |= u64(p.lit[i] > 0) << uint(i); continue }
		mean[i] = mean[i] * 1024 / i64(spare.words)
		alive := max(1024 * 1024 - mean[i] * mean[i], 1) / 1024
		rho2 := clamp(p.near[i] / m * 1024 / m * 1024 / p.keep * 1024 / max(alive, 1), 0, 1024)
		lie[i] = int(4 * (1024 - root(rho2 * 1024)) / 2)
	}
	word: [LAGS + 1]u16
	for &w in word { w = u16(ha.below(d, spare.words)) }
	for t in 0 ..< LISTEN {
		w := &word[t % p.lag]
		if ha.below(d, 1024) >= int(p.keep) { w^ = u16((int(w^) + 1 + ha.below(d, spare.words - 1)) % spare.words) }
		if truth != nil { truth[t] = w^ }
		x := spare.say(spare.inside, w^)
		for i in 0 ..< spare.wires { x ~= u64(ha.below(d, 4096) < lie[i]) << uint(i) }
		s.x[t] = x &~ stuck | lit
	}
	s.n = LISTEN
}

// Who she becomes on the last ticks of a stream: the first Harmonia's own way of growing.
be :: proc "contextless" (s: ^Stream, spare: ^ha.Neighbour, r: ^ha.Record) -> ha.Shape {
	for i in 0 ..< ha.RECORD { r.x[i] = s.x[s.n - ha.RECORD + i] }
	shape, _ := ha.grow(spare, r)
	return shape
}

Finding :: struct {
	verdict:    Verdict,
	shape:      ha.Shape,
	speech:     Speech,
	understood: i64,
	nights:     int,
}
Bed :: struct {
	record: ha.Record,
	night:  Stream,
	glass:  Stream,
	hunt:   Hunt,
}

look :: proc "contextless" (s: ^Stream, spare: ^ha.Neighbour, bed: ^Bed, seed: u32) -> (f: Finding) {
	f.speech = hear_speech(s, spare.wires)
	f.shape = be(s, spare, &bed.record)
	if !f.speech.clear { return }
	f.understood = understood(s, f.shape, spare, &f.speech)
	f.verdict = .SOMETHING_MISSING
	d := ha.dice_from(seed)
	for f.nights = 1; f.nights <= NIGHTS; f.nights += 1 {
		dream_plain(&bed.night, spare, &f.speech, &d)
		p := hear_speech(&bed.night, spare.wires)
		if !p.clear { continue } // a dream in which nobody can be heard says nothing
		shape := be(&bed.night, spare, &bed.record)
		if f.understood * 8 >= understood(&bed.night, shape, spare, &p) * MARGIN { // plain trouble alone can be this bad
			f.verdict = .NOTHING_MISSING
			return
		}
	}
	return
}
