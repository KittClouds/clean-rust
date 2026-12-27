// Working space, one maze ready to run, plans for when to look, and six hands to share the work.
package main

import old "../../labyrinthia/src"
import la "../src"
import "core:fmt"
import "core:slice"
import "core:strings"
import "core:sync"
import "core:thread"

HANDS :: 6

Room :: struct {
	w:           la.Wave,
	x, y:        []i64,
	wire:        []u32,
	open, cells: []u8,
	path:        []u32,
	near, queue: []i32,
	entered:     []bool,
	sum:         []i128,
}
room_make :: proc(cells: int) -> (r: Room) {
	r.x, r.y, r.sum = make([]i64, 4 * cells), make([]i64, 4 * cells), make([]i128, 4 * cells)
	r.wire, r.path = make([]u32, 4 * cells), make([]u32, cells)
	r.open, r.cells = make([]u8, cells), make([]u8, cells)
	r.near, r.queue, r.entered = make([]i32, cells), make([]i32, cells), make([]bool, cells)
	return
}
room_delete :: proc(r: ^Room) {
	delete(r.x); delete(r.y); delete(r.sum); delete(r.wire); delete(r.path); delete(r.open); delete(r.cells); delete(r.near); delete(r.queue); delete(r.entered)
}

dice_for :: proc(group, i: int) -> old.Dice {return {u64(SEED) << 32 + u64(group) << 20 + u64(i)}}

// Digs maze i of a group, hides the door in any cell but the first, and sets the wave up. The dice can be used further.
Kind :: enum {FIRST_TILE, FEELS, MOUTH}
prepare :: proc(r: ^Room, side, loops, group, i, narrow: int, kind := Kind.MOUTH) -> (door: int, dice: old.Dice) {
	n := side * side
	dice = dice_for(group, i)
	old.dig(side, r.cells[:n], r.path[:n], loops, &dice)
	door = 1 + old.below(&dice, n - 1)
	r.w = {x = r.x[:4 * n], y = r.y[:4 * n], wire = r.wire[:4 * n], open = r.open[:n]}
	la.set_up(&r.w, side, r.cells[:n], 0, door, narrow if kind == .MOUTH else 0, kind != .FIRST_TILE)
	if kind != .MOUTH {r.w.door = -1} // these two start inside a cell, and there a door that turns signs only hinders
	if kind == .MOUTH {la.at_mouth(&r.w)} else {la.in_cell(&r.w)}
	return
}

// The chance at the door after 1 .. len(out) ticks.
course :: proc(r: ^Room, door: int, out: []i64) {
	for &v in out {
		la.step(&r.w)
		v = la.chance(&r.w, door)
	}
}

// f is called once for each i, by six hands. What it writes may depend on i only, so the result does not depend on who did it.
each :: proc(n, side: int, data: rawptr, f: proc(data: rawptr, r: ^Room, i: int)) {
	Shared :: struct {
		data: rawptr,
		f:    proc(data: rawptr, r: ^Room, i: int),
		next: int,
		n:    int,
	}
	s := Shared{data, f, 0, n}
	rooms: [HANDS]Room
	hands: [HANDS]^thread.Thread
	Hand :: struct {
		s: ^Shared,
		r: ^Room,
	}
	work: [HANDS]Hand
	for &h, k in hands {
		rooms[k] = room_make(side * side)
		work[k] = {&s, &rooms[k]}
		h = thread.create_and_start_with_poly_data(&work[k], proc(h: ^Hand) {
			for {
				i := sync.atomic_add(&h.s.next, 1)
				if i >= h.s.n {break}
				h.s.f(h.s.data, h.r, i)
			}
		})
	}
	for h, k in hands {
		thread.join(h)
		thread.destroy(h)
		room_delete(&rooms[k])
	}
}

// Three tries one after the other, then from the front again. Chosen on mazes for practice; never on the ones that count.
Try :: struct {
	ticks, echoes: int,
}
Plan :: [3]Try

// Average number of ticks until the door is found, in thousandths. chances[t - 1] is the chance after t ticks without echoes.
Milli :: 1000
NEVER :: 1_000_000_000 * Milli // a mean of this size only says that some mazes are hopeless
expected :: proc(plan: Plan, chances: []i64) -> u64 {
	left, paid := la.ONE, i128(0)
	for t in plan {
		paid += i128(left) * i128(la.price(t.ticks, t.echoes))
		left = la.times(left, la.ONE - clamp(la.after_echoes(chances[t.ticks - 1], t.echoes), 0, la.ONE))
	}
	hit := la.ONE - left
	return u64(min(paid * Milli / i128(hit), NEVER)) if hit > 0 else NEVER
}

// The plan with the smallest mean over the mazes for practice, one try changed at a time. all holds `ticks` chances for each of n mazes.
choose :: proc(all: []i64, ticks, n, most_echoes: int) -> (best: Plan, mean: u64) {
	stride := max(1, ticks / 100)
	best = {{ticks, 0}, {ticks, 0}, {ticks, 0}}
	mean = max(u64)
	for round in 0 ..< 3 {
		before := mean
		for k in 0 ..< 3 {
			for t := stride; t <= ticks; t += stride {
				for e in 0 ..= most_echoes {
					p := best
					p[k] = {t, e}
					if round == 0 {for j in k + 1 ..< 3 {p[j] = p[k]}} // at first the later tries are like this one
					sum: u64
					for i in 0 ..< n {sum += expected(p, all[i * ticks:][:ticks])}
					if sum / u64(n) < mean {best, mean = p, sum / u64(n)}
				}
			}
		}
		if mean == before {break}
	}
	return
}

average :: proc(v: []u64) -> (s: u64) {
	for x in v {s += x}
	return s / u64(len(v))
}
median :: proc(v: []u64) -> u64 {
	c := slice.clone(v, context.temp_allocator)
	slice.sort(c)
	return c[len(c) / 2]
}
percent :: proc(v: i64) -> string {
	n := (i128(v) * 10000 + 1 << (la.BITS - 1)) >> la.BITS
	return fmt.tprintf("%d.%02d%%", n / 100, n % 100)
}

Report :: struct {
	b:              strings.Builder,
	failed, checks: int,
}
check :: proc(r: ^Report, ok: bool, what: string) {
	r.checks += 1
	if !ok {
		r.failed += 1
		if r.failed <= 20 {fmt.printfln("  FAILED %s", what)}
	}
}
put :: proc(r: ^Report, name: string, v: any) {fmt.sbprintf(&r.b, ",\n \"%s\": %v", name, v)}
gate :: proc(r: ^Report, name: string, was: int, text: string) {fmt.printfln("%s %s  %s", name, "PASS" if r.failed == was else "FAIL", text)}
