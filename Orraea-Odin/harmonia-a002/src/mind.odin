// harmonia-a002: the same organs as harmonia-a001, a better head. She feels sooner, remembers who she was, follows more than
// one idea and practises in dreams. She still sees wires, answers and a voice only, and is never told whether an answer was right.
package harmonia_mind

import ha "../../harmonia/src"

RECORD :: 512
BLOCK :: 8 // ticks next to each other resemble each other; they are judged in blocks
BLOCKS :: RECORD / BLOCK
HUNCHES :: 4
ALBUM :: 4

// How she thinks. Set on made-up worlds, see cli/climb.odin.
Manners :: struct {
	first:   int, // ticks until she feels for the first time, then after twice as many, up to `pace`
	pace:    int, // later she feels every so many ticks
	ahead:   int, // so many later moments are listened to
	heard:   int, // a voice that chimes less than one part in so many is not heard
	clearly: int, // a gain must be so many times its own spread, squared and in quarters
	hunches: int, // so many shapes that are not proven yet are tried together with a second organ
	glance:  bool, // drops a shape that is no better than the old one after a quarter of the record
	proof:   int, // a hunch needs so many times the usual proof
	recall:  bool, // tries who she was
	fresh:   int, // is this still the same world? She also feels the last so many ticks alone; 0: never
	dreams:  int, // so many dreams tune what she felt; 0: none
	ill:     bool, // only to test her: her dreams are given a disease the world does not have
	speech:  int, // she grows only if words clearly come back, with so much proof, in quarters; 0: she does not ask
	court:   int, // a rival is worn when fresh ticks say so with so much proof, in quarters; 0: no court, dreams are worn at once
}

// The first Harmonia's way, for comparison: the same rules on a full record.
OLD :: Manners{first = 512, pace = 512, ahead = 4, heard = 10, clearly = 48}

Record :: struct {
	x:     [RECORD]u64,
	truth: [RECORD]u16, // read only when she is led by the truth, for scale
	n:     int,
	usual: [ha.WIRES]i32,
}
Mood :: struct {
	block:     [BLOCKS]i64,
	sum, most: i64,
}

@(private)
know_usual :: proc "contextless" (r: ^Record) {
	r.usual = i32(-r.n)
	for x in r.x[:r.n] { for &u, i in r.usual { u += i32(x >> uint(i) & 1) * 2 } }
}

// Plays the record to a neighbour that has just woken up. What counts: does the world, the next few times this speaker speaks,
// sound like what the neighbour said, more than it usually does?
rehearse :: proc "contextless" (s: ha.Shape, spare: ^ha.Neighbour, r: ^Record, ahead: int, told: bool, mood: ^Mood, old: ^Mood = nil) -> (b: ha.Body) {
	spare.wake(spare.inside)
	b = ha.body_start()
	mood^ = {}
	usual, last, spoken := 0, u64(0), false
	wires, turn, beat := spare.wires, int(s.turn), int(s.beat)
	quarter := r.n / 4 / BLOCK * BLOCK if old != nil else -1
	for x, t in r.x[:r.n] {
		if t == quarter && t > 0 {
			sum := i64(0)
			for v in old.block[:t / BLOCK] { sum += v }
			if mood.sum <= sum {
				mood.sum = min(i64) / 2
				return
			}
		}
		slot := b.slot
		word, _ := ha.together(s, &b, spare, x)
		if word == ha.NOBODY { continue }
		v := 0
		if told {
			v = int(word == r.truth[t])
		} else {
			voice := b.voice[slot]
			if voice != last || !spoken {
				last, usual, spoken = voice, 0, true
				plugged := ha.turn_back(voice, wires - turn, wires) if turn > 0 else voice
				for u, i in r.usual[:wires] { usual += int(u) * (int(plugged >> uint(i) & 1) * 2 - 1) }
			}
			for i := t + beat; i < min(r.n, t + ahead * beat + 1); i += beat {
				v += ha.chime(voice, ha.turn_back(r.x[i], turn, wires), wires) * r.n - usual
			}
		}
		mood.block[t / BLOCK] += i64(v)
		mood.sum += i64(v)
	}
	mood.most = i64(r.n) if told else i64(r.n * r.n * wires * ahead)
	return
}

// The gain in feeling, or 0 if it is not a clear one. Less bad is not good.
better :: proc "contextless" (new, old: ^Mood, blocks, heard, clearly: int) -> (gain: i64) {
	gain = new.sum - old.sum
	if gain <= 0 || new.sum * i64(heard) < new.most { return 0 }
	squares: i128
	for v, i in new.block[:blocks] {
		d := i128(v - old.block[i])
		squares += d * d
	}
	g, n := i128(gain), i128(blocks)
	if 4 * g * g * (n - 1) <= i128(clearly) * (n * squares - g * g) { return 0 }
	return
}

// All shapes that differ from s in one organ, or in memory and drum.
@(private)
next_shape :: proc "contextless" (s: ha.Shape, wires, i: int) -> (n: ha.Shape, ok: bool) {
	n = s
	k := i
	if k == 0 { n.mend = !s.mend; return n, true }
	k -= 1
	if k < (ha.MEMORIES + 1) * ha.BEATS {
		n.memory, n.beat = u8(k / ha.BEATS), u8(k % ha.BEATS + 1)
		return n, true
	}
	k -= (ha.MEMORIES + 1) * ha.BEATS
	if k <= ha.PATIENCES { n.patience = u8(k); return n, true }
	k -= ha.PATIENCES + 1
	if k <= ha.ECHOES { n.echo = u8(k); return n, true }
	k -= ha.ECHOES + 1
	if k < wires { n.turn = u8(k); return n, true }
	return s, false
}

Idea :: struct {
	shape: ha.Shape,
	mood:  Mood,
	body:  ha.Body,
}

Harmonia :: struct {
	shape:   ha.Shape,
	body:    ha.Body,
	manners: Manners,
	told:    bool,
	x:       [RECORD]u64, // the last ticks, round and round
	truth:   [RECORD]u16,
	t, next: int,
	since:   int, // what was before belongs to another world
	record:  Record,
	best, proven, base, trial, rest: Idea,
	hunch:   [HUNCHES]Idea,
	rivals:  [SEATS]Rival,
	seated:  int,
	last:    int, // she felt at this tick
	album:   [ALBUM]ha.Shape,
	known:   int,
	felt, rested: int,
	sleep:   Sleep,
	news:    News,
}
// What happened the last time she felt. Nothing she does depends on it.
News :: struct {
	felt, dreamt: ha.Shape,
	before, after, of: i64, // right answers in the dream with either shape, of so many
}

start :: proc "contextless" (h: ^Harmonia, m: Manners, told := false) {
	h.shape, h.body, h.manners, h.told = ha.REST, ha.body_start(), m, told
	h.t, h.next, h.since, h.known, h.felt, h.rested = 0, m.first, 0, 0, 0, 0
	h.seated, h.last = 0, 0
}

live :: proc "contextless" (h: ^Harmonia, n, spare: ^ha.Neighbour, x: u64, truth := ha.NOBODY) -> (word: u16) {
	if h.t == h.next {
		feel(h, spare)
		h.next = h.t + min(h.t, h.manners.pace)
	}
	h.x[h.t % RECORD], h.truth[h.t % RECORD] = x, truth
	h.t += 1
	word, _ = ha.together(h.shape, &h.body, n, x)
	return
}

@(private)
open_record :: proc "contextless" (h: ^Harmonia, ticks: int) {
	r := &h.record
	r.n = ticks / BLOCK * BLOCK
	for i in 0 ..< r.n { r.x[i], r.truth[i] = h.x[(h.t - r.n + i) % RECORD], h.truth[(h.t - r.n + i) % RECORD] }
	know_usual(r)
}
@(private)
try :: proc "contextless" (h: ^Harmonia, spare: ^ha.Neighbour, s: ha.Shape, i: ^Idea, old: ^Mood = nil) {
	i.shape = s
	i.body = rehearse(s, spare, &h.record, h.manners.ahead, h.told, &i.mood, old if h.manners.glance else nil)
}
@(private)
clearly :: proc "contextless" (h: ^Harmonia, new, old: ^Mood, times := 1) -> bool {
	return better(new, old, h.record.n / BLOCK, h.manners.heard, h.manners.clearly * times) > 0
}

// Do words come back one to four ticks later? If every tick brings another word there is nothing to feel, only luck. The question is
// harmonia-lack-a001's. It needs the wires only, no neighbour.
@(private)
somebody_speaks :: proc "contextless" (r: ^Record, wires, proof: int) -> bool {
	usual := i64(0)
	for u in r.usual[:wires] { usual += i64(u) * i64(u) }
	n := i64(r.n)
	for lag in 1 ..= int(ha.BEATS) {
		sum, squares: i128
		block := i64(0)
		for t in 0 ..< r.n {
			if t + lag < r.n { block += i64(ha.chime(r.x[t], r.x[t + lag], wires)) * n * n - usual }
			if t % BLOCK == BLOCK - 1 { sum, squares, block = sum + i128(block), squares + i128(block) * i128(block), 0 }
		}
		b := i128(r.n / BLOCK)
		if sum > 0 && 4 * sum * sum * (b - 1) > i128(proof) * (b * squares - sum * sum) { return true }
	}
	return false
}

// From rest, one organ at a time, always the one that helps most. Where two things must be right before anything sounds right,
// no single step proves itself: the best unproven ones are hunches, and are tried together with every second organ.
@(private)
grow :: proc "contextless" (h: ^Harmonia, spare: ^ha.Neighbour) {
	m := &h.manners
	try(h, spare, ha.REST, &h.rest)
	h.proven = h.rest
	if m.speech > 0 && !somebody_speaks(&h.record, spare.wires, m.speech) { return }
	if m.recall {
		for s in h.album[:h.known] {
			try(h, spare, s, &h.trial)
			if h.trial.mood.sum > h.proven.mood.sum && clearly(h, &h.trial.mood, &h.rest.mood) { h.proven = h.trial }
		}
	}
	for _ in 0 ..< 8 {
		h.base = h.proven
		n := 0
		for k := 0;; k += 1 {
			s := next_shape(h.base.shape, spare.wires, k) or_break
			if s == h.base.shape { continue }
			try(h, spare, s, &h.trial, &h.base.mood)
			if h.trial.mood.sum > h.proven.mood.sum && clearly(h, &h.trial.mood, &h.base.mood) { h.proven = h.trial }
			if m.hunches == 0 || h.trial.mood.sum <= h.base.mood.sum { continue }
			at := n
			for at > 0 && h.hunch[at - 1].mood.sum < h.trial.mood.sum { at -= 1 }
			if at >= m.hunches { continue }
			n = min(n + 1, m.hunches)
			for j := n - 1; j > at; j -= 1 { h.hunch[j] = h.hunch[j - 1] }
			h.hunch[at] = h.trial
		}
		if h.proven.shape == h.base.shape { // only when no single step will do
			for &i in h.hunch[:n] {
				for k := 0;; k += 1 {
					s := next_shape(i.shape, 0 if i.shape.turn != h.base.shape.turn else spare.wires, k) or_break
					if s == i.shape { continue }
					try(h, spare, s, &h.trial, &h.base.mood)
					// so many pairs are tried that one of them always sounds good by luck: it takes more proof
					if h.trial.mood.sum > h.proven.mood.sum && clearly(h, &h.trial.mood, &h.base.mood, m.proof) { h.proven = h.trial }
				}
			}
		}
		if h.proven.shape == h.base.shape { break }
	}
}

// Dreams, hunches and memories propose. Only the world decides: every rival is heard on ticks that came after it was named.
SEATS :: 8
Rival :: struct {
	shape: ha.Shape,
	from:  int, // the tick at which it was named
	fresh: [BLOCKS]i64, // its feeling on the last ticks, round and round; good from `from` on
}

@(private)
name_rival :: proc "contextless" (h: ^Harmonia, s: ha.Shape) {
	if s == ha.REST && h.seated == 0 { return }
	for o in h.rivals[:h.seated] { if o.shape == s { return } }
	at := h.seated
	if at < SEATS { h.seated += 1 } else { // the one the world likes least makes room, if it has been heard
		least := max(i64)
		at = 0
		for &o, i in h.rivals {
			n, sum := heard_since(h, o.from), i64(0)
			if n < 8 || o.shape == h.shape { continue }
			for b in h.t / BLOCK - n ..< h.t / BLOCK { sum += o.fresh[b % BLOCKS] }
			if sum / i64(n) < least { least, at = sum / i64(n), i }
		}
	}
	h.rivals[at] = {shape = s, from = h.t}
}
@(private)
heard_since :: proc "contextless" (h: ^Harmonia, from: int) -> int { return min(h.t - from, RECORD) / BLOCK }

@(private)
hear_rivals :: proc "contextless" (h: ^Harmonia, spare: ^ha.Neighbour) {
	new := min(h.t - h.last, RECORD)
	open_record(h, min(h.t - h.since, RECORD, 2 * new)) // the first half is for waking up
	n := h.record.n / BLOCK
	for &o in h.rivals[:h.seated] {
		try(h, spare, o.shape, &h.trial)
		for i in max(0, n - new / BLOCK) ..< n { o.fresh[(h.t / BLOCK - n + i) % BLOCKS] = h.trial.mood.block[i] * RECORD / i64(h.record.n) }
	}
}

// Is there a rival that the world clearly likes better than what she just felt?
@(private)
ask_the_court :: proc "contextless" (h: ^Harmonia, felt: ha.Shape, wires: int) -> ha.Shape {
	me := -1
	for &o, i in h.rivals[:h.seated] { if o.shape == felt { me = i } }
	if me < 0 { return felt }
	best, top := felt, i64(0)
	for &o in h.rivals[:h.seated] {
		n := heard_since(h, max(o.from, h.rivals[me].from))
		if n < 8 { continue }
		sum, squares: i128
		own := i64(0)
		for b in h.t / BLOCK - n ..< h.t / BLOCK {
			own += o.fresh[b % BLOCKS]
			d := i128(o.fresh[b % BLOCKS] - h.rivals[me].fresh[b % BLOCKS])
			sum, squares = sum + d, squares + d * d
		}
		if own * i64(h.manners.heard) < i64(n * BLOCK * RECORD * wires * h.manners.ahead) { continue } // less bad is not good here either
		if sum <= 0 || i64(sum) / i64(n) <= top { continue }
		if 4 * sum * sum * i128(n - 1) > i128(h.manners.court) * (i128(n) * squares - sum * sum) { best, top = o.shape, i64(sum) / i64(n) }
	}
	return best
}

// Who should she be?
@(private)
feel :: proc "contextless" (h: ^Harmonia, spare: ^ha.Neighbour) {
	m := &h.manners
	if m.court > 0 { hear_rivals(h, spare) }
	open_record(h, min(h.t - h.since, RECORD))
	grow(h, spare)
	h.best = h.proven
	if m.fresh > 0 && h.record.n > m.fresh { // is this still the same world?
		open_record(h, m.fresh)
		grow(h, spare)
		moved := false
		if h.proven.shape != h.best.shape {
			try(h, spare, h.best.shape, &h.trial)
			moved = clearly(h, &h.proven.mood, &h.trial.mood)
		}
		if moved {
			h.best, h.since, h.seated = h.proven, h.t - m.fresh, 0
		} else {
			open_record(h, min(h.t - h.since, RECORD))
		}
	}
	felt := h.best.shape
	if m.dreams > 0 { dream(h, spare, &h.best) }
	dreamt := h.best.shape
	h.news.felt, h.news.dreamt = felt, dreamt
	if m.court > 0 {
		chosen := ask_the_court(h, felt, spare.wires)
		if chosen != h.best.shape { try(h, spare, chosen, &h.best) }
		name_rival(h, felt)
		name_rival(h, dreamt)
		if m.recall { for s in h.album[:h.known] { name_rival(h, s) } }
	}
	h.last = h.t
	h.felt += 1
	if h.best.shape != h.shape { h.shape, h.body = h.best.shape, h.best.body }
	h.rested += int(h.shape == ha.REST)
	if h.shape != ha.REST { remember(h, h.shape) }
}

@(private)
remember :: proc "contextless" (h: ^Harmonia, s: ha.Shape) { // the latest first
	at := h.known
	for o, i in h.album[:h.known] { if o == s { at = i } }
	if at == h.known { if h.known < ALBUM { h.known += 1 } else { at = ALBUM - 1 } }
	for k := at; k > 0; k -= 1 { h.album[k] = h.album[k - 1] }
	h.album[0] = s
}

