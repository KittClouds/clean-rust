package main

import bx "../../harmonia/boxes"
import ha "../../harmonia/src"
import mi "../src"
import "core:fmt"
import "core:sync"
import "core:thread"

HANDS :: 8
LIFE :: 2048

Room :: struct {
	old:     ha.Harmonia,
	new:     mi.Harmonia,
	a, b:    bx.Toy,
	home, spare: Tile_Room,
}

in_parallel :: proc(n: int, data: rawptr, job: proc(room: ^Room, i: int, data: rawptr)) {
	Work :: struct {
		n, next: int,
		data:    rawptr,
		job:     proc(room: ^Room, i: int, data: rawptr),
	}
	work := Work{n = n, data = data, job = job}
	hands: [HANDS]^thread.Thread
	for &h in hands {
		h = thread.create_and_start_with_poly_data(&work, proc(work: ^Work) {
			room := new(Room)
			defer free(room)
			for {
				i := sync.atomic_add(&work.next, 1)
				if i >= work.n { return }
				work.job(room, i, work.data)
			}
		})
	}
	for h in hands { thread.join(h); thread.destroy(h) }
}

// A made-up life: a toy, and one weather, or two that change over once, or go there and back.
Story :: struct {
	skies: [2]ha.Weather,
	turns: [2]int, // the weather changes at these ticks
}
any_weather :: proc "contextless" (d: ^ha.Dice) -> (w: ha.Weather) {
	pick :: proc "contextless" (d: ^ha.Dice, from, to: int) -> int { return from + ha.below(d, to - from + 1) }
	w.noise, w.stay, w.voices = u32(pick(d, 2, 34)), pick(d, 4, 40), 1
	if ha.below(d, 8) == 0 { w.stay = 1 }
	if ha.below(d, 4) == 0 { w.gusts, w.noise = u32(pick(d, 10, 45)), u32(pick(d, 2, 12)) }
	if ha.below(d, 3) == 0 { w.broken, w.noise = pick(d, 1, 6), min(w.noise, 20) }
	if ha.below(d, 4) == 0 { w.turned = true }
	if ha.below(d, 4) == 0 { w.voices = pick(d, 2, 4) }
	return
}
any_story :: proc "contextless" (d: ^ha.Dice) -> (s: Story) {
	s.skies = {any_weather(d), any_weather(d)}
	switch ha.below(d, 4) {
	case 0: s.turns = {512 + ha.below(d, 1024), LIFE}
	case 1: s.turns = {400 + ha.below(d, 400), 1200 + ha.below(d, 400)}
	case: s.turns = {LIFE, LIFE}
	}
	return
}

Way :: struct {
	name:   string,
	old:    bool,
	told:   bool,
	alone:  bool,
	manners: mi.Manners,
}

live_story :: proc "contextless" (room: ^Room, way: ^Way, seed: u32) -> (hits: i32, asked: int) {
	d := ha.dice_from(seed)
	e := d
	n, spare := bx.toy(&room.a, &d), bx.toy(&room.b, &e)
	story := any_story(&d)
	sky := ha.sky_start(story.skies[0], &n, ~seed)
	ha.harmonia_start(&room.old, .TRUTH if way.told else .FEELING)
	mi.start(&room.new, way.manners, way.told)
	for t in 0 ..< LIFE {
		if t == story.turns[0] { ha.sky_turns(&sky, story.skies[1], &n) }
		if t == story.turns[1] { ha.sky_turns(&sky, story.skies[0], &n) }
		x, truth := ha.blow(&sky, &n)
		told := truth if way.told else ha.NOBODY
		word: u16
		switch {
		case way.alone: word = n.hear(n.inside, x)
		case way.old: word = ha.live(&room.old, &n, &spare, x, told)
		case: word = mi.live(&room.new, &n, &spare, x, told)
		}
		hits += i32(word == truth)
	}
	return hits, spare.asked
}

Race :: struct {ways: []Way, seed: u32, stories: int, hits: []i32, asked: []int}
run_race :: proc(ways: []Way, stories: int, seed: u32) -> (j: Race) {
	j = {ways, seed, stories, make([]i32, len(ways) * stories), make([]int, len(ways) * stories)}
	in_parallel(len(j.hits), &j, proc(room: ^Room, i: int, data: rawptr) {
		j := (^Race)(data)
		j.hits[i], j.asked[i] = live_story(room, &j.ways[i / j.stories], j.seed + u32(i % j.stories))
	})
	return
}
// The lead of the second way over the first, in points, its spread, and the questions each asked in a life.
race :: proc(ways: []Way, stories: int, seed: u32) -> (lead, spread: f64, was, asks: int) {
	j := run_race(ways, stories, seed)
	defer { delete(j.hits); delete(j.asked) }
	n, squares := f64(stories), 0.0
	for i in 0 ..< stories {
		d := f64(j.hits[stories + i] - j.hits[i]) * 100 / LIFE
		lead, squares = lead + d / n, squares + d * d / n
		was += j.asked[i]
		asks += j.asked[stories + i]
	}
	return lead, root((squares - lead * lead) / n), was / stories, asks / stories
}

// Lives every way through the same stories. Prints how often each was right, and against the first way: the lead, its spread and
// how many lives lost more than one point.
compare :: proc(ways: []Way, stories: int, seed: u32) {
	j := run_race(ways, stories, seed)
	defer { delete(j.hits); delete(j.asked) }
	for w, k in ways {
		sum, lead, squares: f64
		worse, asked := 0, 0
		for i in 0 ..< stories {
			v := f64(j.hits[k * stories + i]) * 100 / LIFE
			d := v - f64(j.hits[i]) * 100 / LIFE
			sum, lead, squares = sum + v, lead + d, squares + d * d
			worse += int(d < -1)
			asked += j.asked[k * stories + i]
		}
		n := f64(stories)
		kinds: [5][2]f64 // steady, changing, each straight or turned
		for i in 0 ..< stories {
			d := ha.dice_from(seed + u32(i))
			toy := new(bx.Toy, context.temp_allocator)
			n := bx.toy(toy, &d)
			s := any_story(&d)
			moves := s.turns[0] < LIFE
			q := 3 if moves else 0
			if !moves && s.skies[0].turned {
				sky := ha.sky_start(s.skies[0], &n, ~(seed + u32(i)))
				q = 2 if blind(&n, sky.turn) else 1
			}
			if !moves && s.skies[0].stay == 1 { q = 4 }
			kinds[q][0] += f64(j.hits[k * stories + i]) * 100 / LIFE
			kinds[q][1] += 1
		}
		free_all(context.temp_allocator)
		spread := (squares / n - lead / n * lead / n) / n
		fmt.printfln("%-34s %6.2f  lead %+6.2f  spread %4.2f  lost %4d  asked %7d  straight %5.2f turned %5.2f turned,blind %5.2f changing %5.2f chatter %5.2f", w.name, sum / n, lead / n, spread * spread > 0 ? root(spread) : 0, worse, asked / stories, kinds[0][0] / kinds[0][1], kinds[1][0] / kinds[1][1], kinds[2][0] / kinds[2][1], kinds[3][0] / kinds[3][1], kinds[4][0] / kinds[4][1])
	}
}
root :: proc(v: f64) -> (r: f64) { r = v + 1; for _ in 0 ..< 60 { r = (r + v / r) / 2 }; return }

// With its wires turned by so many places, nearly every word sounds nearly like another proper word: nobody can hear that from outside.
blind :: proc "contextless" (n: ^ha.Neighbour, turn: int) -> bool {
	near := 0
	for w in 0 ..< n.words {
		v := ha.turn_back(n.say(n.inside, u16(w)), n.wires - turn, n.wires)
		for u in 0 ..< n.words { if (n.wires - ha.chime(v, n.say(n.inside, u16(u)), n.wires)) / 2 * 8 <= n.wires { near += 1; break } }
	}
	return near * 10 >= n.words * 9
}
