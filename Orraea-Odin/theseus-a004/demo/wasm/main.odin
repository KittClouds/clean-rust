// The machine of ../../src behind a few functions a page can call. Built as WebAssembly and put into theseus.html by
// ../make_page.py.
package main

import th "../../src"
import "base:runtime"
import "core:mem"
import "core:strings"

room: [48 << 20]u8
arena: mem.Arena
m: th.Machine
n, digits: int
seen: []u8 // one byte per cell, for the page
sums: [8]i32 // finished, moments, wrong, broken, turned, struck, places, by hand
said: [256]u8 // the digit or 255 for each place
rate_of :: proc "contextless" (per_10000: i32) -> u32 { return u32(int(per_10000) * 65536 / 10000) }

ready :: proc "contextless" () -> runtime.Context {
	context = runtime.default_context()
	context.allocator = mem.arena_allocator(&arena)
	return context
}

other_words :: proc() -> string {
	a, _ := strings.replace(th.HEALER, "x = r5", "x = r6", 1)
	b, _ := strings.replace(a, "best = r6", "best = r5", 1)
	return b
}

@(export)
start :: proc "c" (base, power, room_for, harm, p: i32, seed: u32, rule, hands: i32) {
	context = ready()
	mem.arena_init(&arena, room[:])
	n, digits = int(power), int(room_for)
	text := th.HEALER
	if rule == 1 do text = th.ONE_HAND
	if rule == 2 do text, _ = strings.replace(text, "put x k who", "put x k zero", 1)
	line := th.start_line(n, digits)
	r := rate_of(p)
	s := th.Setup{harm = .Cancer, enemy = th.THRIFTY, side = 16, p = r, wire = r, dead = r, spoiled = rate_of(1000), hands = int(hands), seed = u64(seed)}
	m = th.make_machine(s, text, th.multiply_table(int(base)), line, 2 * n + digits + 1)
	m.harm = th.Harm(harm)
	seen = make([]u8, len(m.cells))
	sums, moved, rewritten, events = {}, false, {}, 0
	look()
}

@(export)
damage :: proc "c" (harm, p: i32) {
	m.harm = th.Harm(harm)
	m.p, m.wire = rate_of(p), rate_of(p)
}

@(export)
go_on :: proc "c" () {
	context = ready()
	for _ in 0 ..< 64 do th.event(&m)
	events += 64
	if events < len(m.cells) do return
	events = 0
	m.moments += 1
	th.follow(&m)
	if !moved && sums[4] > i32(len(m.cells) * 3 / 4) {
		// Only so that the shortcut can be used again; a unit test shows that it is as true for the rewritten rule.
		moved = true
		m.dna = rewritten
		for i in 0 ..< len(m.cells) do th.look_over(&m, i)
	}
	if sums[0] == 0 && th.finished(&m) do sums[0] = i32(m.moments)
}

@(export)
meteor :: proc "c" (cx, cy, side: i32) {
	context = ready()
	for x in 0 ..< m.places do for dy in 0 ..< int(side) do for dx in 0 ..< int(side) {
		i := x * m.area + (int(cy) + dy + 16 - int(side) / 2) % 16 * 16 + (int(cx) + dx + 16 - int(side) / 2) % 16
		if m.speed[i] > 0 do th.strike(&m, i)
	}
	look()
}

// Writes the same rule in other words into a share of the cells, values untouched.
@(export)
rewrite :: proc "c" (percent: i32) {
	context = ready()
	was := m.harm
	cancer := m.enemy_dna
	code, _ := th.assemble(other_words())
	copy(m.enemy_dna[:], code[:])
	m.harm = .Stranger
	for i in 0 ..< len(m.cells) do if m.speed[i] > 0 && th.hit(&m.rng, rate_of(100 * percent)) do th.strike(&m, i)
	copy(rewritten[:], m.enemy_dna[:])
	m.harm, m.enemy_dna = was, cancer
	look()
}
rewritten: [th.RING]u64
events: int // of the current moment; every machine has a multiple of 256 cells
moved: bool // most cells carry the rewritten rule, so that one now counts as the machine's own

// Fills `seen`: 0 right, 1 wrong value, 2 broken rule, 3 cancer, 4 dead for good, 5 the rewritten rule and right, 6 that and wrong.
@(export)
look :: proc "c" () {
	context = ready()
	wrong, broken, turned := 0, 0, 0
	for x in 0 ..< m.places {
		votes: [16]int
		waiting := 0
		for &c, k in m.cells[x * m.area:][:m.area] {
			i := x * m.area + k
			v := th.newest(&c)
			time := int(v >> 6)
			votes[v & 15] += 1
			waiting += int(v >> 4 & 3 > 0)
			off := abs(time - m.reached[x]) > 8 || u8(v & 63) != th.true_value(&m, x, time)
			same :: proc(c: ^th.Body, dna: ^[th.RING]u64, words := th.RING) -> bool {
				for w in 0 ..< words do if c[w] != dna[w] do return false
				return true
			}
			state := u8(off)
			if m.speed[i] == 0 do state = 4
			else if same(&c, &rewritten) do state = 5 + u8(off)
			else if moved || !m.clean[i] do state = 3 if same(&c, &m.enemy_dna, 6) else 2 // six words hold the whole cancer
			seen[i] = state
			wrong += int(off)
			broken += int(state == 2 || state == 3)
			turned += int(state >= 5)
		}
		best := 0
		for count, d in votes do if count > votes[best] do best = d
		said[x] = u8(best) | (64 if 2 * waiting > m.area else 0) | (128 if u8(best) != th.true_value(&m, x, max(int)) & 15 else 0)
	}
	sums[1], sums[2], sums[3], sums[4] = i32(m.moments), i32(wrong), i32(broken), i32(turned)
	sums[5], sums[6], sums[7] = i32(m.strikes), i32(m.places), i32(m.by_hand)
}

@(export)
cells_at :: proc "c" () -> [^]u8 { return raw_data(seen) }
@(export)
sums_at :: proc "c" () -> [^]i32 { return raw_data(sums[:]) }
@(export)
said_at :: proc "c" () -> [^]u8 { return raw_data(said[:]) }

main :: proc() {}
