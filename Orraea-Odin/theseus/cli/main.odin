// usage: theseus outdir [quick]. Writes votes.json, holes.json, runs.json, life.json, cases.json and long.json.
package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:sync"
import "core:thread"
import "core:time"
import th "../src"

quick: bool
threads := 8
problems: int // broken expectations, counted from any thread

expect :: proc(ok: bool, what: string, args: ..any) {
	if ok do return
	sync.atomic_add(&problems, 1)
	fmt.eprintf("PROBLEM ")
	fmt.eprintfln(what, ..args)
}

// Runs job(0 ..< n) on a few threads.
share_out :: proc(n: int, job: proc(i: int), on := 0) {
	Work :: struct {
		at, n: int,
		job:   proc(i: int),
	}
	w := Work{0, n, job}
	ts := make([]^thread.Thread, min(on if on > 0 else threads, n))
	defer delete(ts)
	for &t in ts do t = thread.create_and_start_with_data(&w, proc(data: rawptr) {
		w := (^Work)(data)
		for {
			i := sync.atomic_add(&w.at, 1)
			if i >= w.n do return
			w.job(i)
		}
	})
	for t in ts {
		thread.join(t)
		thread.destroy(t)
	}
}

outdir: string

save :: proc(name: string, b: ^strings.Builder) {
	path := fmt.tprintf("%s/%s", outdir, name)
	if os.write_entire_file(path, b.buf[:]) != nil do expect(false, "could not write %s", path)
	strings.builder_destroy(b)
}

// ---- which votes heal, and how much failure they survive

Vote_Row :: struct {
	v:                th.Vote,
	name:             string,
	eroder:           bool,
	closes12, closes24: int,
	lasts:            [3]int, // with 1, 2, 3 votes per answer; -1 when not measured
	heals:            [3]int, // the same; -1 also when a hole does not close even without failures
}
votes: [dynamic]Vote_Row

vote_job :: proc(i: int) {
	r := &votes[i]
	r.eroder = th.is_eroder(r.v)
	r.closes12, r.closes24 = th.hole_closes(r.v, 64, 64, 12, 400), th.hole_closes(r.v, 64, 64, 24, 800)
	expect(r.eroder == (r.closes24 >= 0), "criterion and simulation disagree on a vote of %d", r.v.n)
	side, ticks, seeds := 64, 1500, 3
	if quick do side, ticks, seeds = 32, 300, 1
	for u in 0 ..< 3 {
		r.lasts[u], r.heals[u] = -1, -1
		if u != 1 && r.name == "" do continue
		r.lasts[u] = th.shadow_limit(r.v, u + 1, 16, side, ticks, seeds)
		r.heals[u] = th.healing_limit(r.v, u + 1, 300, 2 if quick else 6)
	}
}

write_ask :: proc(b: ^strings.Builder, v: th.Vote) {
	v := v
	fmt.sbprint(b, "[")
	for a, i in v.ask[:v.n] do fmt.sbprintf(b, "%s[%d,%d]", "," if i > 0 else "", a.dx, a.dy)
	fmt.sbprint(b, "]")
}

votes_table :: proc() {
	for h in th.Healer do append(&votes, Vote_Row{v = th.healer(h), name = fmt.aprint(h)})
	for n in ([4]int{3, 5, 7, 9}) do for v in th.window_votes(n) do append(&votes, Vote_Row{v = v})
	share_out(len(votes), vote_job)
	b := strings.builder_make()
	fmt.sbprint(&b, "{\"votes\":[\n")
	for r, i in votes {
		fmt.sbprintf(&b, "%s{{\"name\":\"%s\",\"n\":%d,\"ask\":", ",\n" if i > 0 else "", r.name, r.v.n)
		write_ask(&b, r.v)
		fmt.sbprintf(&b, ",\"eroder\":%v,\"closes12\":%d,\"closes24\":%d,\"lasts\":[%d,%d,%d],\"heals\":[%d,%d,%d]}}", r.eroder, r.closes12, r.closes24, r.lasts[0], r.lasts[1], r.lasts[2], r.heals[0], r.heals[1], r.heals[2])
	}
	fmt.sbprint(&b, "\n]}\n")
	save("votes.json", &b)
}

// ---- holes: one struck patch and nothing else

// Does a set of wrong cells, the same in every sheet, vanish? 0 never within the limit, otherwise the tick.
band_heals :: proc(v: th.Vote, w, h, rows, columns: int) -> bool {
	s := th.make_shadow(1, w, h, 1, v)
	defer th.free_shadow(&s)
	for y in 0 ..< h do s.wrong[y] = s.mask if y < rows else (u64(1) << uint(columns)) - 1
	for _ in 0 ..< 40 * (w + h) {
		if th.shadow_count(&s) == 0 do return true
		th.shadow_vote(&s)
		s.wrong, s.voted = s.voted, s.wrong
	}
	return false
}

holes_table :: proc() {
	b := strings.builder_make()
	fmt.sbprint(&b, "{\"sheet\":32,\"healers\":[\n")
	for h, i in th.Healer {
		v := th.healer(h)
		fmt.sbprintf(&b, "%s{{\"name\":\"%v\",\"closes\":[", ",\n" if i > 0 else "", h)
		largest := 0
		for side in 1 ..= 31 {
			t := th.hole_closes(v, 32, 32, side, 2000)
			if t >= 0 && largest == side - 1 do largest = side
			fmt.sbprintf(&b, "%s%d", "," if side > 1 else "", t)
		}
		row, column := 32, 32 // the thinnest band right round the sheet that never closes
		for k in 1 ..= 31 do if !band_heals(v, 32, 32, k, 0) {row = k; break}
		for k in 1 ..= 31 do if !band_heals(v, 32, 32, 0, k) {column = k; break}
		fmt.sbprintf(&b, "],\"largest_square_that_closes\":%d,\"thinnest_row_band_that_stays\":%d,\"thinnest_column_band_that_stays\":%d}}", largest, row, column)
	}
	fmt.sbprint(&b, "\n]}\n")
	save("holes.json", &b)
}

// ---- machines that really compute

runs: [dynamic]th.Run
outcomes: []th.Outcome

run_job :: proc(i: int) {
	c := runs[i]
	start, last := make([]u8, c.places), make([]u8, c.places)
	defer {delete(start);delete(last)}
	th.start_values(c.program, start, 7)
	outcomes[i] = th.run_machine(c, start, 10, last)
}

runs_table :: proc() {
	chances := [Harm_Set][]int {
		.Weak = {10, 50, 100, 200, 300, 500, 800},
		.Great = {600, 1000, 1500, 2000, 2500, 3000},
	}
	ticks := 40 if quick else 1000
	for program in th.Program do for h in th.Healer do for kind in th.Harm do for w in ([3]int{8, 16, 32}) {
		set := Harm_Set.Great if h == .Great else .Weak
		if h == .Great && w != 32 || h == .Block && kind != .Liar || quick && w == 32 && h != .Great do continue
		for p in chances[set] do append(&runs, th.Run{program = program, healer = h, kind = kind, places = 310 if program == .Double else 256, w = w, h = w, ticks = ticks, p = p, seed = u64(w * 100000 + p)})
	}
	// one disaster in the middle of ordinary failures, and cells that are dead for good
	for h in ([5]th.Healer{.Cross, .Block, .Classic, .Tee, .Great}) {
		c := th.Run{program = .Rule110, healer = h, kind = .Liar, places = 64, w = 64, h = 64, ticks = 3 * ticks, p = 80}
		for hole in ([5]int{8, 16, 24, 32, 40}) {
			c.hole, c.seed = hole, u64(hole)
			append(&runs, c)
		}
		c = th.Run{program = .Double, healer = h, kind = .Liar, places = 310, w = 32, h = 32, ticks = ticks, p = 100}
		for dead in ([6]int{50, 100, 200, 400, 800, 1200}) {
			c.dead, c.seed = dead, u64(dead)
			append(&runs, c)
		}
	}
	outcomes = make([]th.Outcome, len(runs))
	share_out(len(runs), run_job)
	b := strings.builder_make()
	fmt.sbprint(&b, "{\"runs\":[\n")
	for c, i in runs {
		o := outcomes[i]
		fmt.sbprintf(&b, "%s{{\"program\":\"%v\",\"healer\":\"%v\",\"harm\":\"%v\",\"places\":%d,\"side\":%d,\"ticks\":%d,\"p\":%d,\"dead\":%d,\"hole\":%d,\"seed\":%d,", ",\n" if i > 0 else "", c.program, c.healer, c.kind, c.places, c.w, c.ticks, c.p, c.dead, c.hole, c.seed)
		fmt.sbprintf(&b, "\"first_wrong\":%d,\"ran\":%d,\"failures\":%d,\"most_wrong\":%d,\"right\":%v}}", o.first_wrong, o.ticks, o.failures, o.most_wrong, o.right)
	}
	fmt.sbprint(&b, "\n]}\n")
	save("runs.json", &b)
}

Harm_Set :: enum {
	Weak,
	Great,
}

// ---- how life grows with the size of the sheets

Life :: struct {
	h:              th.Healer,
	p, side:        int,
	lives:          [16]int, // tick of death, 0 for alive at the end
}
lives: [dynamic]Life
LIFE_TICKS :: 4000

life_job :: proc(i: int) {
	l := &lives[i]
	for &t, k in l.lives do t = th.shadow_life(th.healer(l.h), 16, l.side, 2, LIFE_TICKS / 10 if quick else LIFE_TICKS, th.per_10000(l.p), u64(i * 100 + k))
}

life_table :: proc() {
	chances := #partial [th.Healer][]int {
		.Cross   = {120, 150, 200},
		.Block   = {650, 750, 850},
		.Classic = {180, 210, 250},
		.Tee     = {300, 400, 500},
	}
	for ps, h in chances do for p in ps do for side in ([7]int{4, 6, 8, 12, 16, 24, 32}) do append(&lives, Life{h = h, p = p, side = side})
	share_out(len(lives), life_job)
	b := strings.builder_make()
	fmt.sbprintf(&b, "{{\"ticks\":%d,\"lives\":[\n", LIFE_TICKS / 10 if quick else LIFE_TICKS)
	for l, i in lives {
		fmt.sbprintf(&b, "%s{{\"healer\":\"%v\",\"p\":%d,\"side\":%d,\"died\":[", ",\n" if i > 0 else "", l.h, l.p, l.side)
		for t, k in l.lives do fmt.sbprintf(&b, "%s%d", "," if k > 0 else "", t)
		fmt.sbprint(&b, "]}")
	}
	fmt.sbprint(&b, "\n]}\n")
	save("life.json", &b)
}

// ---- small runs written out tick by tick, for the Python check, each beside its shadow

cases_table :: proc() {
	b := strings.builder_make()
	fmt.sbprint(&b, "{\"cases\":[\n")
	first := true
	for program in th.Program do for h in th.Healer do for kind in th.Harm {
		c := th.Run{program = program, healer = h, kind = kind, places = 24, w = 13, h = 11, ticks = 60, p = 1500 if h == .Great else 400, seed = u64(int(h) * 10 + int(kind))}
		start := make([]u8, c.places)
		defer delete(start)
		th.start_values(program, start, 11)
		fmt.sbprintf(&b, "%s{{\"program\":\"%v\",\"healer\":\"%v\",\"harm\":\"%v\",\"places\":%d,\"w\":%d,\"h\":%d,\"p\":%d,\"seed\":%d,\"start\":", "" if first else ",\n", program, h, kind, c.places, c.w, c.h, c.p, c.seed)
		first = false
		write_values(&b, start)
		fmt.sbprint(&b, ",\"wrong\":[")
		trace(&b, c, start)
		fmt.sbprint(&b, "}")
	}
	fmt.sbprint(&b, "\n]}\n")
	save("cases.json", &b)
}

write_values :: proc(b: ^strings.Builder, v: []u8) {
	fmt.sbprint(b, "[")
	for x, i in v do fmt.sbprintf(b, "%s%d", "," if i > 0 else "", x)
	fmt.sbprint(b, "]")
}

// Wrong cells after every tick, then the last reading. The shadow is hit by the same failures; every wrong cell must lie in it.
trace :: proc(b: ^strings.Builder, c: th.Run, start: []u8) {
	v := th.healer(c.healer)
	s := th.make_sheaf(c.program, c.places, c.w, c.h, v)
	d := th.make_shadow(c.places, c.w, c.h, 2 if c.program == .Double else 3, v)
	defer {th.free_sheaf(&s);th.free_shadow(&d)}
	truth, other := make([]u8, c.places), make([]u8, c.places)
	failed := make([]u64, c.places * c.h)
	defer {delete(truth);delete(other);delete(failed)}
	copy(truth, start)
	th.fill(&s, truth)
	r := th.Rng{c.seed}
	for t in 1 ..= c.ticks {
		th.tick(&s)
		th.step_values(c.program, truth, other)
		truth, other = other, truth
		th.harm(&s, &r, c.kind, th.per_10000(c.p), truth, failed)
		th.shadow_vote(&d)
		th.shadow_compute(&d)
		for f, i in failed do d.wrong[i] |= f
		n, outside := 0, 0
		for x in 0 ..< c.places do for y in 0 ..< c.h {
			m := th.wrong_row(&s, x, y, truth)
			n += int(th.popcount(m))
			outside += int(th.popcount(m &~ d.wrong[x * c.h + y]))
		}
		expect(outside == 0, "%d wrong cells outside the shadow", outside)
		fmt.sbprintf(b, "%s%d", "," if t > 1 else "", n)
	}
	seen := make([]u8, c.places)
	defer delete(seen)
	th.read_out(&s, seen)
	fmt.sbprintf(b, "],\"shadow\":%d,\"read\":", th.shadow_count(&d))
	write_values(b, seen)
}

// ---- the long computations

Long :: struct {
	run:  th.Run,
	last: []u8,
	o:    th.Outcome,
}
longs: [4]Long

long_job :: proc(i: int) {
	l := &longs[i]
	start := make([]u8, l.run.places)
	defer delete(start)
	th.start_values(.Double, start, 0)
	l.last = make([]u8, l.run.places)
	l.o = th.run_machine(l.run, start, 100, l.last)
	expect(l.o.right && l.o.first_wrong == 0, "long run %d went wrong at tick %d", i, l.o.first_wrong)
}

long_table :: proc() {
	k := 50 if quick else 1
	// the first three stay below the healing limit of their vote; the last is far above it and lives on luck and size
	longs[0].run = {program = .Double, healer = .Classic, kind = .Liar, places = 1510, w = 16, h = 16, ticks = 5000 / k, p = 100, seed = 1}
	longs[1].run = {program = .Double, healer = .Tee, kind = .Liar, places = 3012, w = 24, h = 24, ticks = 10000 / k, p = 200, seed = 2}
	longs[2].run = {program = .Double, healer = .Great, kind = .Liar, places = 905, w = 32, h = 32, ticks = 3000 / k, p = 1000, seed = 3}
	longs[3].run = {program = .Double, healer = .Great, kind = .Liar, places = 303, w = 48, h = 48, ticks = 1000 / k, p = 2500, seed = 4}
	share_out(len(longs), long_job, len(longs))
	b := strings.builder_make()
	fmt.sbprint(&b, "{\"long\":[\n")
	for l, i in longs {
		fmt.sbprintf(&b, "%s{{\"healer\":\"%v\",\"places\":%d,\"side\":%d,\"ticks\":%d,\"p\":%d,\"failures\":%d,\"most_wrong\":%d,\"right\":%v,\"number\":\"", ",\n" if i > 0 else "", l.run.healer, l.run.places, l.run.w, l.run.ticks, l.run.p, l.o.failures, l.o.most_wrong, l.o.right)
		#reverse for d in l.last do fmt.sbprint(&b, d)
		fmt.sbprint(&b, "\"}")
	}
	fmt.sbprint(&b, "\n]}\n")
	save("long.json", &b)
}

main :: proc() {
	if len(os.args) < 2 {
		fmt.eprintln("usage: theseus outdir [quick] [threads]")
		os.exit(2)
	}
	outdir = os.args[1]
	for a in os.args[2:] {
		if a == "quick" do quick = true
		else if n, ok := strconv.parse_int(a); ok do threads = n
	}
	start := time.tick_now()
	// the long computations take one thread each; the rest is shared out over the others meanwhile
	threads = max(1, threads - len(longs))
	background := thread.create_and_start(long_table)
	lap :: proc(what: string, start: time.Tick) { fmt.printfln("%-28s %.1f s", what, time.duration_seconds(time.tick_since(start))) }
	votes_table()
	lap("votes", start)
	holes_table()
	cases_table()
	lap("holes and small runs", start)
	runs_table()
	lap("machines", start)
	life_table()
	lap("life against size", start)
	thread.join(background)
	thread.destroy(background)
	lap("long computations", start)
	fmt.printfln("THESEUS_FAILED=%d SECONDS=%.0f", problems, time.duration_seconds(time.tick_since(start)))
	if problems > 0 do os.exit(1)
}
