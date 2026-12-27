package harmonia_why

import tr "../../harmonia-trio-a001/src"
import fm "../../ferryman/src"
import ha "../../harmonia/src"
import "core:math/bits"

TURNS :: 40 // beginnings

// A faculty for worlds that change on every other tick. The speaker stays with a word for a while, so two neighbouring ticks show the same word
// in both guises. Ferryman brings every wire of the odd ticks to the wire of the even ticks that it goes along with, or always contradicts.
// No word has to be known for that.
Beat :: struct {
	on:    bool,
	order: [ha.WIRES]u8, // on odd ticks wire i is taken from place order[i]
	flip:  u64, // and turned over if set here
	mask:  u64, // wires that are upside down on every tick, once the beat is gone
}
// Is there a beat of two? Neighbours differ much more than ticks that are two apart.
has_beat :: proc "contextless" (x: ^[tr.LISTEN]u64, wires: int) -> bool {
	count: [2][65]int
	for t in 2 ..< tr.LISTEN { for by in 1 ..= 2 { count[by - 1][bits.count_ones(x[t] ~ x[t - by])] += 1 } }
	middle: [2]int
	for c, k in count { so_far := 0; for v, d in c { so_far += v; if so_far * 2 >= tr.LISTEN - 2 { middle[k] = d; break } } }
	return middle[0] > 2 * middle[1] && middle[0] >= middle[1] + 2
}
find_beat :: proc(b: ^Beat, k: ^tr.Desk, x: ^[tr.LISTEN]u64, wires: int) {
	b^ = {}
	both: [ha.WIRES][ha.WIRES]i32
	for t := 0; t < tr.LISTEN; t += 2 {
		for i in 0 ..< wires { for j in 0 ..< wires { both[i][j] += i32((x[t] >> uint(i) ~ x[t + 1] >> uint(j)) & 1) } }
	}
	for i in 0 ..< wires { for j in 0 ..< wires { c := both[i][j]; k.cost[i * wires + j] = min(c, tr.LISTEN / 2 - c) } }
	s: fm.State
	if !fm.state_init(&s, wires) { return }
	r := fm.op_lapjv(&k.chain, &s, k.cost[:wires * wires])
	if r.status != .OK_EXACT && r.status != .OK_EXACT_MULTIPLE_OPTIMA { return }
	for i in 0 ..< wires {
		j := s.row_assign[i]
		b.order[i] = j
		if both[i][j] > tr.LISTEN / 4 { b.flip |= 1 << uint(i) }
	}
	b.on = true
}
even_out :: proc "contextless" (b: ^Beat, x: []u64, from, wires: int) {
	if !b.on { return }
	for &v, t in x {
		if (from + t) & 1 == 1 {
			y := u64(0)
			for i in 0 ..< wires { y |= v >> b.order[i] & 1 << uint(i) }
			v = y ~ b.flip
		}
		v ~= b.mask
	}
}
// Evening out the odd ticks brings them to the even ones, and those may have wires upside down. Ferryman sorts once as he always does, and once
// with leave to turn wires over. How far two moments are apart does not depend on that, so the beginnings can be guessed as before.
right_way_up :: proc(k: ^tr.Desk, x: ^[tr.LISTEN]u64, voice: []u64, wires: int, pins: []tr.Answer, seed: u32) -> (mask: u64) {
	plain, _ := sort_and_turn(k, x, voice, wires, pins, seed, false)
	turned, m := sort_and_turn(k, x, voice, wires, pins, seed, true)
	return m if turned * 4 < plain * 3 else 0
}
@(private)
sort_and_turn :: proc(k: ^tr.Desk, world: ^[tr.LISTEN]u64, voice: []u64, wires: int, pins: []tr.Answer, seed: u32, turn: bool) -> (least_loss: int, mask: u64) {
	d := ha.dice_from(seed)
	x: [tr.SAMPLE]u64
	for &v, i in x { v = world[i * (tr.LISTEN / tr.SAMPLE) + 1] }
	least_loss = max(int)
	for _ in 0 ..< TURNS {
		want: [tr.SAMPLE]u64
		pick: [2 * tr.CHAIN]u64
		n := min(len(pins), tr.CHAIN)
		for p in 0 ..< n { pick[p], want[p] = world[pins[p].at], voice[pins[p].word] }
		n += tr.CHAIN
		for p in n - tr.CHAIN ..< n {
			pick[p] = x[ha.below(&d, tr.SAMPLE)]
			least, ties := max(int), 0
			for v in voice {
				off := 0 if turn else abs(int(bits.count_ones(v)) - int(bits.count_ones(pick[p])))
				for q in 0 ..< p { off += abs(int(bits.count_ones(v ~ want[q])) - int(bits.count_ones(pick[p] ~ pick[q]))) }
				if off < least { least, ties = off, 0 }
				if off == least { ties += 1; if ha.below(&d, ties) == 0 { want[p] = v } }
			}
		}
		from := pick[:n]
		order: [ha.WIRES]u8
		over: u64
		before := max(int)
		for _ in 0 ..= tr.ROUNDS {
			off: [ha.WIRES][ha.WIRES]i32
			row, column: [ha.WIRES][tr.ROWS]u64
			for v, t in from { for i in 0 ..< wires { column[i][t / 64] |= v >> uint(i) & 1 << uint(t % 64); row[i][t / 64] |= want[t] >> uint(i) & 1 << uint(t % 64) } }
			all := i32(len(from) + len(pins) * tr.PIN)
			for i in 0 ..< wires { for j in 0 ..< wires {
				for r in 0 ..< tr.ROWS { off[i][j] += i32(bits.count_ones(row[i][r] ~ column[j][r])) }
				for p in pins { off[i][j] += i32((voice[p.word] >> uint(i) ~ world[p.at] >> uint(j)) & 1) * tr.PIN }
				k.cost[i * wires + j] = min(off[i][j], all - off[i][j]) if turn else off[i][j]
			} }
			s: fm.State
			if !fm.state_init(&s, wires) { return }
			r := fm.op_lapjv(&k.chain, &s, k.cost[:wires * wires])
			if r.status != .OK_EXACT && r.status != .OK_EXACT_MULTIPLE_OPTIMA { return }
			over = 0
			for i in 0 ..< wires { order[i] = s.row_assign[i]; if turn && off[i][order[i]] * 2 > all { over |= 1 << uint(i) } }
			loss := 0
			for v, t in x {
				y := u64(0)
				for i in 0 ..< wires { y |= v >> order[i] & 1 << uint(i) }
				y ~= over
				least := 65
				for o in voice { if b := int(bits.count_ones(y ~ o)); b < least { least, want[t] = b, o } }
				loss += least
			}
			for p in pins {
				y := u64(0)
				for i in 0 ..< wires { y |= world[p.at] >> order[i] & 1 << uint(i) }
				loss += int(bits.count_ones(y ~ over ~ voice[p.word])) * tr.PIN
			}
			from = x[:]
			if loss < least_loss {
				least_loss, mask = loss, 0
				for i in 0 ..< wires { if over >> uint(i) & 1 == 1 { mask |= 1 << order[i] } }
			}
			if loss >= before { break }
			before = loss
		}
	}
	return
}
