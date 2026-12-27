// harmonia-friends: Harmonia and two other tiles of this house, imported as they are. Ferryman sorts plugs that follow no rule. Prismatic
// says which single question would settle most. She feels, invents, asks and decides. None of them can do this alone.
// This file: ideas, how they feel, and how the world decides.
package harmonia_friends

import hi "../../harmonia-invents-a001/src"
import ha "../../harmonia/src"

LISTEN :: hi.LISTEN
ORDER_SIGNS :: #config(ORDER_SIGNS, 16) // an order without a rule takes long to say: as long as a recipe of so many signs

Idea :: struct {
	glasses: hi.Glasses, // worn first
	order:   [ha.WIRES]u8, // then wire i is taken from place order[i]
	sorted:  bool, // is there an order?
	shape:   ha.Shape,
	feels:   i64,
	was, is: int, // of 1,024, when the world decided
	said:    [LISTEN]u16, // what is heard with it, tick by tick
	since:   int, // it was made when so many answers were known; only later ones can speak for it
}

dress :: proc "contextless" (f: ^Idea, x: []u64, from, wires: int) {
	hi.wear(&f.glasses, x, from, wires)
	if f.sorted { for &v in x { v = hi.gather(v, &f.order, wires) } }
}

Bed :: struct {
	world, crumpled, glass: [LISTEN]u64,
	record:                 ha.Record,
	voice:                  [256]u64,
	voices:                 int,
}
meet :: proc "contextless" (bed: ^Bed, world: ^[LISTEN]u64, spare: ^ha.Neighbour) {
	bed.world, bed.voices = world^, spare.words
	hi.crumple(&bed.world, &bed.crumpled, spare.wires)
	for w in 0 ..< spare.words { bed.voice[w] = spare.say(spare.inside, u16(w)) }
}

@(private)
hear_part :: proc "contextless" (bed: ^Bed, x: ^[LISTEN]u64, part: int) {
	for i in 0 ..< ha.RECORD { bed.record.x[i] = x[part * ha.RECORD + i] }
	ha.know_usual(&bed.record)
}
@(private)
late_by :: proc "contextless" (g: ^hi.Glasses) -> (n: int) { for &r in g.recipe[:g.n] { n += hi.late(&r) }; return }

// As in harmonia-invents-a001 (private there): how well the world, a little later, goes together with what the neighbour says now.
@(private)
feel :: proc "contextless" (s: ha.Shape, spare: ^ha.Neighbour, r: ^ha.Record, late: int, mood: ^ha.Mood) {
	spare.wake(spare.inside)
	b := ha.body_start()
	mood^ = {}
	wires, turn, beat := spare.wires, int(s.turn), int(s.beat)
	voice, spoken := u64(0), false
	usual := 0
	for x, t in r.x {
		slot := b.slot
		word, _ := ha.together(s, &b, spare, x)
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

// How much better the world sounds with this idea than a crumpled world does, less what it costs to say it.
feel_idea :: proc "contextless" (bed: ^Bed, f: ^Idea, spare: ^ha.Neighbour) {
	f.feels = 0
	for side in 0 ..< 2 {
		bed.glass = bed.world if side == 0 else bed.crumpled
		dress(f, bed.glass[:], 0, spare.wires)
		hear_part(bed, &bed.glass, 1)
		m: ha.Mood
		feel(f.shape, spare, &bed.record, late_by(&f.glasses), &m)
		for v in m.block { f.feels += v if side == 0 else -v }
	}
	signs := ORDER_SIGNS if f.sorted else 0
	for r in f.glasses.recipe[:f.glasses.n] { signs += int(r.n) }
	if f.feels > 0 { f.feels = f.feels / 128 * i64(max(0, 128 - hi.SIMPLE * signs)) }
}
grow_behind :: proc "contextless" (bed: ^Bed, f: ^Idea, spare: ^ha.Neighbour) {
	bed.glass = bed.world
	dress(f, bed.glass[:], 0, spare.wires)
	hear_part(bed, &bed.glass, 1)
	g := f^
	g.shape, _ = ha.grow(spare, &bed.record)
	feel_idea(bed, &g, spare)
	if g.feels > f.feels { f^ = g }
}
listen_with :: proc "contextless" (bed: ^Bed, f: ^Idea, spare: ^ha.Neighbour) {
	bed.glass = bed.world
	dress(f, bed.glass[:], 0, spare.wires)
	b := ha.body_start()
	spare.wake(spare.inside)
	for x, t in bed.glass { f.said[t], _ = ha.together(f.shape, &b, spare, x) }
}

Says :: enum u8 {NO, SOUNDS_RIGHT, SOUNDS_BETTER}

// Reality decides, on ticks that had no part in the finding. SOUNDS_BETTER is the rule of harmonia-invents-a001: clearly better than who she
// is, clearly better than in a crumpled world, and worth it. SOUNDS_RIGHT asks for less: these are real words, whoever said them. That alone
// is never enough. Only answers may then speak for it.
world_says :: proc "contextless" (bed: ^Bed, fresh: ^[LISTEN]u64, from: int, old: ha.Shape, f: ^Idea, spare: ^ha.Neighbour) -> Says {
	Side :: enum {OLD, NEW, CRUMPLED}
	sum, squares: [Side]i128
	crumpled: [LISTEN]u64
	hi.crumple(fresh, &crumpled, spare.wires)
	own, before: i128
	for part in 0 ..< LISTEN / ha.RECORD {
		m: [Side]ha.Mood
		hear_part(bed, fresh, part)
		feel(old, spare, &bed.record, 0, &m[.OLD])
		for side in Side.NEW ..= Side.CRUMPLED {
			bed.glass = fresh^ if side == .NEW else crumpled
			dress(f, bed.glass[:], from, spare.wires)
			hear_part(bed, &bed.glass, part)
			feel(f.shape, spare, &bed.record, late_by(&f.glasses), &m[side])
		}
		for v, i in m[.NEW].block {
			own, before = own + i128(v), before + i128(m[.OLD].block[i])
			for side in Side {
				d := i128(v - m[side].block[i]) if side != .NEW else i128(v)
				sum[side] += d
				squares[side] += d * d
			}
		}
	}
	clear :: proc "contextless" (sum, squares: i128) -> bool { return sum > 0 && sum * sum > ha.CLEARLY * squares }
	most := i128(ha.RECORD * ha.RECORD * spare.wires * ha.AHEAD * (LISTEN / ha.RECORD))
	f.was, f.is = int(before * 1024 / most), int(own * 1024 / most)
	if own * ha.HEARD < most || !clear(sum[.NEW], squares[.NEW]) || !clear(sum[.CRUMPLED], squares[.CRUMPLED]) { return .NO }
	if (f.is - f.was < hi.WORTH && f.is < 3 * max(f.was, 1)) || !clear(sum[.OLD], squares[.OLD]) { return .SOUNDS_RIGHT }
	return .SOUNDS_BETTER
}
