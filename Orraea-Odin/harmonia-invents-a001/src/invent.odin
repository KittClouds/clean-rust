package harmonia_invents

import ha "../../harmonia/src"

LISTEN :: 1024 // ticks she hunts on; then as many fresh ones decide
BASES :: #config(BASES, 8) // glasses over which she tries a second pair
KEEP :: 24 // so many of the best looking are really tried on
GROW :: 4 // behind so many of those she also grows her organs
VOICES :: 256
WORTH :: #config(WORTH, 250) // of 1,024: new glasses must let her understand so much more, or three times as much. Else she keeps her old ears

SIMPLE :: #config(SIMPLE, 4) // so many 128ths of what glasses promise are taken off for every sign

Album :: struct { // what she made up earlier in life
	recipe: [16]Recipe,
	n:      int,
}

Find :: struct {
	glasses: Glasses,
	looks:   i32, // how much more the world looks like words than a crumpled world does
	shape:   ha.Shape,
	feels:   i64, // the same with ears instead of eyes, by the neighbour itself
	was, is, same: int, // of 1,024, when the world decided: how well she understood before, does now, and in how many ticks both say the same
}
Bed :: struct {
	view:                    [2]View,
	world, crumpled:         [LISTEN]u64,
	glass:                   [LISTEN]u64,
	record:                  ha.Record,
	now, before:             [2][LOOKS]u64,
	best:                    [KEEP]Find,
	n:                       int,
	voice:                   [VOICES]u64,
	voices:                  int,
	looked:                  int, // recipes looked through
	album:                   Album,
	painted:                 bool, // a control: she does not ask whether the picture is painted on the glass
}

// The same wires, each at another time. Every wire keeps its own habits, but nobody speaks.
crumple :: proc "contextless" (from, to: ^[LISTEN]u64, wires: int) {
	to^ = {}
	for i in 0 ..< wires {
		away := (i + 1) * 397
		for t in 0 ..< LISTEN { to[t] |= from[(t + away) % LISTEN] & (1 << uint(i)) }
	}
}

@(private)
moments :: proc "contextless" (x: ^[LISTEN]u64, now, before: ^[LOOKS]u64) {
	for k in 0 ..< LOOKS { now[k], before[k] = x[moment(k)], x[moment(k) - 1] }
}

@(private)
keep :: proc "contextless" (bed: ^Bed, g: Glasses, looks: i32) {
	at := bed.n
	for at > 0 && bed.best[at - 1].looks < looks { at -= 1 }
	if at >= KEEP { return }
	bed.n = min(bed.n + 1, KEEP)
	for k := bed.n - 1; k > at; k -= 1 { bed.best[k] = bed.best[k - 1] }
	bed.best[at] = {glasses = g, looks = looks}
}

// How long it takes to say what these glasses are. What stands in her notebook has a name: one word.
@(private)
signs :: proc "contextless" (g: ^Glasses, a: ^Album) -> (n: int) {
	next: for &r in g.recipe[:g.n] {
		for &known in a.recipe[:a.n] { if known == r { n += 1; continue next } }
		n += int(r.n)
	}
	return
}

// Looks through every recipe on the shelf, worn over `base`.
@(private)
look_all :: proc(bed: ^Bed, s: ^Shelf, base: Glasses) {
	base := base
	for side in 0 ..< 2 {
		bed.glass = bed.world if side == 0 else bed.crumpled
		wear(&base, bed.glass[:], 0, s.wires)
		moments(&bed.glass, &bed.now[side], &bed.before[side])
		light_up(&bed.view[side], s, &bed.now[side], &bed.before[side])
	}
	voice := bed.voice[:bed.voices]
	under := signs(&base, &bed.album)
	for &m in s.made {
		looks: i32
		bar := bed.best[bed.n - 1].looks if bed.n == KEEP else 0
		for k in 0 ..< LOOKS {
			if k == LOOKS / 3 && looks * 6 < bar { break } // far behind after a third: not worth more time
			looks -= nearest(through(&bed.view[0], s, &m, k), voice)
			if !bed.painted { looks += nearest(through(&bed.view[1], s, &m, k), voice) }
		}
		if bed.painted { looks += i32(LOOKS * s.wires) }
		if looks <= bar { continue }
		top := Glasses{{m.recipe, {}}, 1}
		looks = looks * i32(128 - SIMPLE * (under + signs(&top, &bed.album))) / 128
		if looks <= bar { continue }
		g := base
		g.recipe[g.n] = m.recipe
		g.n += 1
		keep(bed, g, looks)
	}
	bed.looked += len(s.made)
}

@(private)
late_by :: proc "contextless" (g: ^Glasses) -> (n: int) { for &r in g.recipe[:g.n] { n += late(&r) }; return }

// How well the world, a little later, goes together with what the neighbour says now; tick by tick, in blocks.
@(private)
feel :: proc "contextless" (s: ha.Shape, spare: ^ha.Neighbour, r: ^ha.Record, late: int, mood: ^ha.Mood, said: []u16 = nil) {
	spare.wake(spare.inside)
	b := ha.body_start()
	mood^ = {}
	wires, turn, beat := spare.wires, int(s.turn), int(s.beat)
	voice, spoken := u64(0), false
	usual := 0
	for x, t in r.x {
		slot := b.slot
		word, _ := ha.together(s, &b, spare, x)
		if said != nil { said[t] = word }
		if word == ha.NOBODY { continue }
		if b.voice[slot] != voice || !spoken {
			voice, spoken, usual = b.voice[slot], true, 0
			plugged := ha.turn_back(voice, wires - turn, wires) if turn > 0 else voice
			for u, i in r.usual[:wires] { usual += int(u) * (int(plugged >> uint(i) & 1) * 2 - 1) }
		}
		v := 0
		for k in 1 ..= ha.AHEAD {
			at := t + late + k * beat
			if at < ha.RECORD { v += ha.chime(voice, ha.turn_back(r.x[at], turn, wires), wires) * ha.RECORD - usual }
		}
		mood.block[t / ha.BLOCK] += i64(v)
	}
}
@(private)
hear_part :: proc "contextless" (bed: ^Bed, x: ^[LISTEN]u64, part: int) {
	for i in 0 ..< ha.RECORD { bed.record.x[i] = x[part * ha.RECORD + i] }
	ha.know_usual(&bed.record)
}
@(private)
feel_both :: proc "contextless" (bed: ^Bed, f: ^Find, spare: ^ha.Neighbour) {
	f.feels = 0
	for side in 0 ..< (1 if bed.painted else 2) {
		bed.glass = bed.world if side == 0 else bed.crumpled
		wear(&f.glasses, bed.glass[:], 0, spare.wires)
		hear_part(bed, &bed.glass, 1)
		m: ha.Mood
		feel(f.shape, spare, &bed.record, late_by(&f.glasses), &m)
		for v in m.block { f.feels += v if side == 0 else -v }
	}
	if f.feels > 0 { f.feels = f.feels / 128 * i64(128 - SIMPLE * signs(&f.glasses, &bed.album)) }
}

// Her best idea about the ticks in bed.world. `shape` is who she is now.
invent :: proc(bed: ^Bed, s: ^Shelf, album: ^Album, shape: ha.Shape, spare: ^ha.Neighbour) -> (best: Find) {
	crumple(&bed.world, &bed.crumpled, s.wires)
	bed.voices = spare.words
	for w in 0 ..< spare.words { bed.voice[w] = spare.say(spare.inside, u16(w)) }
	bed.n, bed.looked, bed.album = 0, 0, album^
	look_all(bed, s, {})
	base: [BASES]Glasses
	n := 0
	for &r in album.recipe[:album.n] { if n < BASES { base[n] = {{r, {}}, 1}; n += 1 } }
	for &f in bed.best[:bed.n] {
		if n == BASES { break }
		if f.glasses.recipe[0] == PLAIN_GLASS { continue }
		base[n] = f.glasses
		n += 1
	}
	for b in base[:n] { look_all(bed, s, b) }
	// Now with ears.
	try :: proc "contextless" (bed: ^Bed, best, f: ^Find, spare: ^ha.Neighbour) {
		feel_both(bed, f, spare)
		if f.feels > best.feels { best^ = f^ }
	}
	best = {shape = shape}
	feel_both(bed, &best, spare)
	for &f in bed.best[:bed.n] { f.shape = ha.REST; try(bed, &best, &f, spare) }
	for &f, i in bed.best[:bed.n] { // the best feeling ones first
		top := i
		for k in i + 1 ..< bed.n { if bed.best[k].feels > bed.best[top].feels { top = k } }
		f, bed.best[top] = bed.best[top], f
	}
	for &f in bed.best[:min(bed.n, GROW)] {
		bed.glass = bed.world
		wear(&f.glasses, bed.glass[:], 0, s.wires)
		hear_part(bed, &bed.glass, 1)
		f.shape, _ = ha.grow(spare, &bed.record)
		try(bed, &best, &f, spare)
	}
	return
}

// Reality decides, on ticks that had no part in the finding. The idea must sound clearly better than who she is, and clearly
// better than it does in a crumpled world.
world_agrees :: proc "contextless" (bed: ^Bed, fresh: ^[LISTEN]u64, from: int, old: ha.Shape, f: ^Find, spare: ^ha.Neighbour) -> bool {
	if f.glasses.n == 0 { return false } // nothing was invented
	Side :: enum {OLD, NEW, CRUMPLED}
	sum, squares: [Side]i128
	crumple(fresh, &bed.crumpled, spare.wires)
	own, before: i128
	said: [2][ha.RECORD]u16
	f.same = 0
	for part in 0 ..< LISTEN / ha.RECORD {
		m: [Side]ha.Mood
		hear_part(bed, fresh, part)
		feel(old, spare, &bed.record, 0, &m[.OLD], said[0][:])
		for side in Side.NEW ..= Side.CRUMPLED {
			bed.glass = fresh^ if side == .NEW else bed.crumpled
			wear(&f.glasses, bed.glass[:], from, spare.wires)
			hear_part(bed, &bed.glass, part)
			feel(f.shape, spare, &bed.record, late_by(&f.glasses), &m[side], said[1][:] if side == .NEW else nil)
		}
		for w, t in said[0] { f.same += int(w == said[1][t] && w != ha.NOBODY) }
		for v, i in m[.NEW].block {
			own, before = own + i128(v), before + i128(m[.OLD].block[i])
			for side in Side {
				d := i128(v - m[side].block[i]) if side != .NEW else i128(v)
				sum[side] += d
				squares[side] += d * d
			}
		}
	}
	most := i128(ha.RECORD * ha.RECORD * spare.wires * ha.AHEAD * (LISTEN / ha.RECORD))
	f.was, f.is = int(before * 1024 / most), int(own * 1024 / most)
	if own * ha.HEARD < most || f.is - f.was < WORTH && f.is < 3 * max(f.was, 1) { return false }
	for side in Side {
		if side == .CRUMPLED && bed.painted { continue }
		if sum[side] <= 0 || sum[side] * sum[side] <= ha.CLEARLY * squares[side] { return false }
	}
	return true
}
