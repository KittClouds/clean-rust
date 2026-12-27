package harmonia_mind

import ha "../../harmonia/src"

// A dream: the neighbour's spare copy says words she picks herself, and they are damaged just as the last ticks were. In her own
// dream she knows which word it was, so she can count right answers instead of feeling for them. The world is asked nothing.

Sleep :: struct {
	guess:  [RECORD]u16, // what was probably said, looking back
	early:  [RECORD]u16,
	night:  Record,
	moods:  [2]Mood,
	dice:   ha.Dice,
}

// Listens to the record forwards and backwards. Where the two disagree, a word began or ended: the better chime counts.
@(private)
look_back :: proc "contextless" (h: ^Harmonia, spare: ^ha.Neighbour, s: ha.Shape) {
	r, z := &h.record, &h.sleep
	n, wires, beat := r.n, spare.wires, int(s.beat)
	b := ha.body_start()
	spare.wake(spare.inside)
	for i in 0 ..< n { z.early[i], _ = ha.together(s, &b, spare, r.x[i]) }
	b = ha.body_start()
	spare.wake(spare.inside)
	for i in 0 ..< n { z.guess[n - 1 - i], _ = ha.together(s, &b, spare, r.x[n - 1 - i]) }
	for i in 0 ..< n {
		a, c := z.early[i], z.guess[i]
		if a == c || a == ha.NOBODY { continue }
		if c == ha.NOBODY { z.guess[i] = a; continue }
		va, vc, lead := spare.say(spare.inside, a), spare.say(spare.inside, c), 0
		for k := -1; k <= 1; k += 1 {
			at := i + k * beat
			if at < 0 || at >= n { continue }
			x := ha.turn_back(r.x[at], int(s.turn), wires)
			lead += (ha.chime(va, x, wires) - ha.chime(vc, x, wires)) * (2 if k == 0 else 1)
		}
		if lead > 0 { z.guess[i] = a }
	}
}

// Other words at the same times, through the same damage.
@(private)
fall_asleep :: proc "contextless" (h: ^Harmonia, spare: ^ha.Neighbour, s: ha.Shape) {
	r, z := &h.record, &h.sleep
	n, wires, beat, turn := r.n, spare.wires, int(s.beat), int(s.turn)
	lit, seen: [ha.WIRES][2]i32
	for i in 0 ..< n {
		if z.guess[i] == ha.NOBODY { continue }
		v, x := spare.say(spare.inside, z.guess[i]), ha.turn_back(r.x[i], turn, wires)
		for w in 0 ..< uint(wires) {
			k := v >> w & 1
			seen[w][k] += 1
			lit[w][k] += i32(x >> w & 1)
		}
	}
	stuck := u64(0) // these wires say the same whatever the word is
	for w in 0 ..< wires {
		a, b := i64(max(seen[w][0], 1)), i64(max(seen[w][1], 1))
		gap := abs(i64(lit[w][1]) * a - i64(lit[w][0]) * b)
		stuck |= u64(gap * 4 < a * b) << uint(w)
	}
	z.night.n = n
	for i in 0 ..< n {
		x, g := ha.turn_back(r.x[i], turn, wires), z.guess[i]
		if g == ha.NOBODY { // nobody knows what was said here
			z.night.truth[i] = ha.NOBODY
			if i >= beat && z.night.truth[i - beat] != ha.NOBODY { z.night.truth[i] = z.night.truth[i - beat] } else { z.night.truth[i] = u16(ha.below(&z.dice, spare.words)) }
		} else if i >= beat && z.guess[i - beat] == g {
			z.night.truth[i] = z.night.truth[i - beat]
		} else {
			w := u16(ha.below(&z.dice, spare.words))
			if i >= beat && w == z.night.truth[i - beat] { w = u16((int(w) + 1) % spare.words) }
			z.night.truth[i] = w
		}
		was := spare.say(spare.inside, g) if g != ha.NOBODY else spare.say(spare.inside, z.night.truth[i])
		says := spare.say(spare.inside, z.night.truth[i])
		y := (says ~ was ~ x) &~ stuck | x & stuck
		if h.manners.ill { // wires 0, 3, 6 ... turned over and heavy rain
			for w := 0; w < wires; w += 3 { y ~= 1 << uint(w) }
			for w in 0 ..< wires { y ~= u64(ha.below(&z.dice, 4) == 0) << uint(w) }
		}
		z.night.x[i] = ha.turn_back(y, wires - turn, wires) if turn > 0 else y
	}
}

// From what she felt, organ by organ, to what is right most often in her dreams. Her ears stay: a dream knows no other plug.
@(private)
dream :: proc "contextless" (h: ^Harmonia, spare: ^ha.Neighbour, best: ^Idea) {
	z := &h.sleep
	z.dice = ha.dice_from(u32(h.t))
	look_back(h, spare, best.shape)
	count :: proc "contextless" (h: ^Harmonia, spare: ^ha.Neighbour, s: ha.Shape, mood: ^Mood, bar := min(i64)) -> (first: i64) { // gives up after a first dream below the bar
		mood^ = {}
		m: Mood
		z := &h.sleep
		z.dice = ha.dice_from(u32(h.t))
		for night in 0 ..< h.manners.dreams {
			fall_asleep(h, spare, h.trial.shape)
			rehearse(s, spare, &z.night, 0, true, &m)
			for v, i in m.block { mood.block[i] += v }
			mood.sum += m.sum
			if night > 0 { continue }
			first = m.sum
			if first < bar { return }
		}
		return
	}
	h.trial.shape = best.shape // whose dream it is
	shape := best.shape
	top := &z.moods[0]
	bar := count(h, spare, shape, top)
	h.news.before, h.news.of = top.sum, i64(h.record.n * h.manners.dreams)
	for _ in 0 ..< 3 {
		found := shape
		for k := 0;; k += 1 {
			s := next_shape(shape, 0, k) or_break
			if s == shape { continue }
			first := count(h, spare, s, &z.moods[1], bar if h.manners.glance else min(i64))
			if better(&z.moods[1], top, h.record.n / BLOCK, 1 << 20, h.manners.clearly) > 0 { found, bar, top^ = s, first, z.moods[1] }
		}
		if found == shape { break }
		shape = found
	}
	h.news.after = top.sum
	if shape != best.shape { try(h, spare, shape, best) }
}
