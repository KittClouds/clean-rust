package seeker_tiles

import "core:strings"
import "core:testing"
import ap "../../apate/src"
import hq "../../holotsugi-qst/src"
import kf "../../kintsugi-fano/src"

@(private = "file")
run_heal :: proc(h: ^Heal) -> (steps: int) {
	for heal_step(h) do steps += 1
	return
}

// Beat by beat must be what the tile's own heal does, whatever was broken and in whatever way.
@(test)
heal_is_the_tiles_own :: proc(t: ^testing.T) {
	h := new(Heal)
	defer free(h)
	r := Rng{11}
	ends: [Heal_State]int
	for trial in 0 ..< 400 {
		heal_start(h, Heal_Scene(trial % 3))
		for _ in 0 ..< 1 + below(&r, 3) {
			heal_use(h, below(&r, 2) == 0 ? .SMASH : .SCRIBBLE, below(&r, 32), below(&r, 32), 4 + below(&r, 25), {})
		}
		sheet := h.sheet
		end, rounds := kf.heal(&sheet)
		run_heal(h)
		testing.expect(t, h.sheet == sheet)
		testing.expect_value(t, h.round, rounds)
		testing.expect_value(t, h.state != .STUCK, end == .WHOLE)
		ends[h.state] += 1
	}
	testing.expect(t, ends[.MENDED] > 20 && ends[.STUCK] > 20) // both really happened
	testing.expect_value(t, ends[.MENDED] + ends[.STUCK] + ends[.OTHER], 400)
}

@(test)
heal_the_promise_and_the_limit :: proc(t: ^testing.T) {
	h := new(Heal)
	defer free(h)
	for scene in Heal_Scene {
		heal_start(h, scene)
		testing.expect(t, kf.sound(&h.sheet) && heal_wrong(h) == 0 && !heal_step(h))
		for y in 0 ..< 32 do for x in 0 ..< 32 { // the README's promise, wherever the hammer falls
			if (x + y) % 5 != 0 do continue
			heal_restore(h)
			testing.expect(t, heal_use(h, .SMASH, x, y, 21, {}))
			testing.expect_value(t, heal_lost(h), 21 * 21)
			run_heal(h)
			testing.expect_value(t, h.state, Heal_State.MENDED)
			gold := 0
			for m in h.mended do gold += int(m)
			testing.expect_value(t, gold, 21 * 21) // the seams show the hole, no more and no less
		}
		heal_restore(h)
		heal_use(h, .SMASH, 16, 16, 26, {}) // more is gone than the rest can tell
		run_heal(h)
		testing.expect_value(t, h.state, Heal_State.STUCK)
		testing.expect(t, heal_lost(h) > 0)
	}
}

@(test)
heal_same_again :: proc(t: ^testing.T) {
	h := new(Heal)
	defer free(h)
	heal_start(h, .CAT)
	testing.expect(t, !heal_again(h)) // nothing has happened yet
	heal_use(h, .SCRIBBLE, 9, 20, 18, {})
	broken := h.sheet
	path: [dynamic]kf.Sheet
	defer delete(path)
	for heal_step(h) do append(&path, h.sheet)
	last, state := h.sheet, h.state
	testing.expect(t, heal_again(h) && h.sheet == broken && h.state == .HURT)
	n := 0
	for heal_step(h) {
		testing.expect(t, h.sheet == path[n])
		n += 1
	}
	testing.expect(t, n == len(path) && h.sheet == last && h.state == state)
}

// Painting moves the notes along: what was painted is what comes back.
@(test)
heal_paint_survives :: proc(t: ^testing.T) {
	h := new(Heal)
	defer free(h)
	heal_start(h, .HEART)
	for i in 5 ..< 25 do testing.expect(t, heal_use(h, .PAINT, i, 12, 1, {250, u8(i), 3}))
	testing.expect(t, kf.sound(&h.sheet) && h.picture[12 * 32 + 7] == {250, 7, 3})
	heal_use(h, .SMASH, 14, 12, 21, {})
	testing.expect(t, !heal_use(h, .PAINT, 1, 1, 1, {1, 2, 3})) // not on a broken sheet
	run_heal(h)
	testing.expect_value(t, h.state, Heal_State.MENDED)
	testing.expect(t, h.picture[12 * 32 + 7] == {250, 7, 3})
	testing.expect(t, !heal_use(h, .SMASH, -1, 5, 8, {}) && !heal_use(h, .SMASH, 5, 32, 8, {}))
}

// The game on the bench must be the attack Apate worked out, played on the sealed tracker.
@(test)
trick_is_the_tiles_own :: proc(t: ^testing.T) {
	k := new(Trick)
	defer free(k)
	trick_start(k, 1, 50)
	testing.expect(t, !trick_ready(k) && !trick_step(k)) // no plan yet
	for tracker in Trick_Tracker {
		k.tracker = tracker
		job := trick_job(k)
		lies: Lies
		sides := trick_plan(job, &lies)
		testing.expect(t, trick_take_plan(k, job, &lies) && trick_ready(k))
		for trick_step(k) {}
		s: ap.State
		wrong, spent := ap.suffer(&s, tracker == .V3 ? .V3 : .SHIELD, k.keys[:], lies[:])
		testing.expect_value(t, k.sides, wrong)
		testing.expect_value(t, k.sides, sides)
		testing.expect_value(t, k.spent, spent)
		testing.expect(t, spent <= TRICK_PURSES[0])
		if tracker == .V3 do testing.expect_value(t, k.wrong * ap.DIE, wrong) // no die, no luck
		answers, n := k.answers, k.wrong
		trick_again(k)
		testing.expect(t, k.t == 0 && k.wrong == 0)
		for trick_step(k) {}
		testing.expect(t, k.answers == answers && k.wrong == n) // the die falls the same way too
	}
	// the published row for 80 signs: V3 21, Shield 18.5
	testing.expect_value(t, trick_average(k), 18.5)
	job := trick_job(k)
	trick_start(k, 2, 50)
	testing.expect(t, !trick_take_plan(k, job, &k.lies)) // a plan for the game before
}

@(test)
trick_chance :: proc(t: ^testing.T) {
	k := new(Trick)
	defer free(k)
	k.liar = .CHANCE
	total: [Trick_Tracker]int
	for seed in u64(1) ..= 40 do for tracker in Trick_Tracker do for purse in 0 ..< 4 {
		k.tracker, k.purse = tracker, purse
		trick_start(k, seed, 50)
		for trick_step(k) {}
		testing.expect_value(t, k.spent, TRICK_PURSES[purse])
		testing.expect(t, k.t == TRICK_TICKS && !trick_step(k))
		if purse == 0 do total[tracker] += k.wrong
	}
	testing.expect(t, total[.V3] < 40) // under one wrong answer a game where Apate gets 21
}

// The body's life on the bench, checked against the tile called directly.
@(test)
alive_is_the_tiles_own :: proc(t: ^testing.T) {
	l: Alive
	defer alive_destroy(&l)
	alive_start(&l, 5)
	alive_do(&l, .NOISE, 0)
	alive_do(&l, .BYTE, 0xA7)
	alive_step(&l)
	testing.expect_value(t, u32(l.body), hq.word(0xA7))
	for c in uint(0) ..< 32 { // any cell lost, any cell turned
		alive_do(&l, .KNOCK, 1 << c)
		testing.expect(t, l.lost == 1 << c)
		alive_step(&l)
		testing.expect(t, l.lost == 0 && l.never == 0 && l.grew == 1 << c && u32(l.body) == hq.word(0xA7))
		alive_do(&l, .TURN, 1 << c)
		testing.expect(t, u32(l.body) == hq.word(0xA7) ~ 1 << c)
		alive_step(&l)
		testing.expect(t, u32(l.body) == hq.word(0xA7))
	}
	alive_do(&l, .BYTE, 0x13)
	for _ in 0 ..< 10 do alive_step(&l)
	testing.expect_value(t, alive_says(&l), 0x13)
	alive_do(&l, .KNOCK, 0xFFFF_FFFF) // nothing left to grow from
	alive_step(&l)
	testing.expect_value(t, l.never, 32)
}

// Every sighting handed to the tile again by hand: same body, same program, same score.
@(test)
alive_score_recounted :: proc(t: ^testing.T) {
	l: Alive
	defer alive_destroy(&l)
	alive_start(&l, 9)
	alive_do(&l, .NOISE, 25) // enough for both to be wrong now and then
	alive_do(&l, .WANDER, 1)
	body: hq.Body
	packed: hq.Packed
	right, packed_right, changes := 0, 0, 0
	for i in 0 ..< 600 {
		before := l.byte
		alive_step(&l)
		changes += int(l.byte != before)
		testing.expect(t, l.seen ~ l.wrong == hq.word(l.byte))
		if i == 0 do body, packed = hq.Body(l.seen), hq.packed_start(l.seen)
		else {
			body = hq.see(body, l.seen)
			hq.packed_step(&packed, l.seen)
		}
		says, _ := hq.read(u32(body))
		right += int(says == u16(l.byte))
		packed_right += int(packed.answer == l.byte)
		testing.expect(t, l.body == body && l.packed == packed && l.right == right && l.packed_right == packed_right)
	}
	testing.expect(t, changes > 5 && right < 600 && right > 100)
}

@(test)
alive_same_again :: proc(t: ^testing.T) {
	l: Alive
	defer alive_destroy(&l)
	alive_start(&l, 77)
	testing.expect(t, !alive_again(&l))
	r := Rng{3}
	alive_do(&l, .WANDER, 1)
	bodies: [dynamic]hq.Body
	defer delete(bodies)
	for _ in 0 ..< 900 {
		if below(&r, 12) == 0 do alive_do(&l, Alive_Deed(below(&r, 5)), u32(next(&r)) & (below(&r, 2) == 0 ? 0x33 : 0xF0F0))
		alive_step(&l)
		append(&bodies, l.body)
	}
	alive_do(&l, .TURN, 7) // after the last beat: must come back too
	end, right, past, events := l.body, l.right, l.past, len(l.events)
	for _ in 0 ..< 2 {
		testing.expect(t, alive_again(&l))
		n := 0
		for alive_step(&l) {
			testing.expect(t, l.body == bodies[n])
			n += 1
		}
		testing.expect(t, n == 900 && l.body == end && l.right == right && l.past == past && !l.replay)
	}
	// only the end of it, and still the same
	testing.expect(t, alive_again(&l, 50) && l.t == 850 && l.from == 850 && l.body == bodies[849])
	for alive_step(&l) {}
	testing.expect(t, l.t == 900 && l.body == end && l.right == right && l.past == past)
	testing.expect(t, alive_again(&l, 5000) && l.t == 0)
	// a hand in the middle of a replay starts a new run from there
	alive_again(&l)
	for _ in 0 ..< 100 do alive_step(&l)
	alive_do(&l, .NOISE, 0)
	testing.expect(t, !l.replay && len(l.events) < events && l.events[len(l.events) - 1].at == 100)
	alive_step(&l)
	testing.expect_value(t, l.t, 101)
}

// "Level with an ordinary 4-byte program, not better": the bench must not make it look otherwise.
@(test)
alive_beside_the_ordinary_program :: proc(t: ^testing.T) {
	body, packed: int
	for seed in u64(1) ..= 60 {
		l: Alive
		alive_start(&l, seed)
		alive_do(&l, .WANDER, 1)
		for _ in 0 ..< 400 do alive_step(&l)
		body += l.right
		packed += l.packed_right
		alive_destroy(&l)
	}
	testing.expect(t, body > 60 * 400 * 7 / 10 && abs(body - packed) < 60 * 400 / 10)
}

@(test)
map_reads_and_agrees :: proc(t: ^testing.T) {
	m: Map
	defer map_destroy(&m)
	testing.expect(t, map_load(&m))
	testing.expect(t, len(m.nodes) > 170 && len(m.edges) > 300 && len(m.date) == 10)
	find :: proc(m: ^Map, name: string) -> int {
		for n, i in m.nodes do if n.name == name do return i
		return -1
	}
	link :: proc(m: ^Map, a, b: string) -> bool {
		for e in m.edges do if e.from == find(m, a) && e.to == find(m, b) && !e.tools do return true
		return false
	}
	testing.expect(t, link(&m, "apate", "qst-v3") && link(&m, "holotsugi-qst", "qst-v3") && !link(&m, "qst-v3", "apate"))
	benches: [Bench]int
	for n, i in m.nodes {
		benches[n.bench] += 1
		testing.expect(t, n.name != "" && n.folder != "" && !strings.contains(n.folder, ":"))
		testing.expect_value(t, find(&m, n.name), i) // names are unique
	}
	testing.expect(t, benches[.HEAL] == 1 && benches[.TRICK] == 2 && benches[.ALIVE] == 1)
	for e in m.edges do testing.expect(t, e.from != e.to)
	// a damaged file is refused, not drawn
	bad: Map
	defer map_destroy(&bad)
	testing.expect(t, !map_load(&bad, "N\ta\ttile\t0.1\t0.2\t\ta\thold\tx\nE\t0\t4\tcode\n") && !map_load(&bad, ""))
}
