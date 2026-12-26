package main

import "core:fmt"
import "core:strings"
import "core:sync"
import "core:thread"
import "core:time"
import dy "../src"

Creature :: struct {
	name: string,
	w, h: int,
}

@(rodata)
LOSS_CREATURES := [5]Creature{{"8x4", 8, 4}, {"16x8", 16, 8}, {"16x16", 16, 16}, {"32x16", 32, 16}, {"32x32", 32, 32}}
@(rodata)
WRONG_CREATURES := [5]Creature{{"8x4", 8, 4}, {"16x8", 16, 8}, {"32x16", 32, 16}, {"64x32", 64, 32}, {"128x64", 128, 64}}

LOSS_STEPS :: 33 // lost = n * i / 32
WRONG_STEPS :: 25 // wrong = n * i / 64, up to 37.5 %
LOSS_TRIALS :: 2000
SHORT_CAP :: 300_000 // the line "every short law" only where there are at most this many
CASES :: 2 // trials per step kept for the Python check

// ---- lost cells ----

Loss_Ctx :: struct {
	g:       dy.Grid,
	T, D, S: dy.Laws,
	short:   bool,
}

Loss_Case :: struct {
	lost:           [dynamic]i32,
	left_t, left_d: int,
	knowable:       bool,
}

Loss_Job :: struct {
	ci, step, lost:                         int,
	healed_t, healed_d, healed_s, possible: int,
	problems:                               int,
	cases:                                  [dynamic]Loss_Case,
}

// Exactly k of n cells, at random.
pick :: proc(r: ^dy.Rng, order: []i32, k: int) {
	for i in 0 ..< len(order) { order[i] = i32(i) }
	for i in 0 ..< k {
		j := i + dy.below(r, len(order) - i)
		order[i], order[j] = order[j], order[i]
	}
}

loss_job :: proc(ctx: ^Loss_Ctx, j: ^Loss_Job, trials: int) {
	g := &ctx.g
	pt, pd := dy.make_peeler(&ctx.T), dy.make_peeler(&ctx.D)
	ps: dy.Peeler
	if ctx.short { ps = dy.make_peeler(&ctx.S) }
	defer { dy.free_peeler(&pt); dy.free_peeler(&pd); if ctx.short { dy.free_peeler(&ps) } }
	r := dy.Rng{u64(0x1057) << 40 | u64(j.ci) << 16 | u64(j.step)}
	order := make([]i32, g.n)
	defer delete(order)
	for trial in 0 ..< trials {
		truth := dy.sow(g, dy.next(&r) & (u64(1) << uint(g.k) - 1))
		pick(&r, order, j.lost)
		lost: dy.Set
		for c in order[:j.lost] { dy.put(&lost, c) }
		start := truth
		for c in order[:j.lost] { dy.take(&start, c) } // what was there is forgotten
		know := dy.recoverable(g, &lost)
		heal :: proc(p: ^dy.Peeler, start, truth: dy.Set, lost: dy.Set, words: int) -> (ok: bool, left: int, right: bool) {
			s := start
			l := dy.peel(p, &s, lost)
			left = dy.count(&l, words)
			return left == 0, left, left > 0 || s == truth
		}
		ht, lt, rt := heal(&pt, start, truth, lost, g.words)
		hd, ld, rd := heal(&pd, start, truth, lost, g.words)
		hs := hd
		rs := true
		if ctx.short { hs, _, rs = heal(&ps, start, truth, lost, g.words) }
		j.problems += check(rt && rd && rs, "%s loss %d: a regrown sheet is not the true one", LOSS_CREATURES[j.ci].name, j.lost)
		j.problems += check((!ht || hd) && (!hd || hs) && (!hs || know), "%s loss %d: more laws healed less, or healed the unknowable", LOSS_CREATURES[j.ci].name, j.lost)
		j.healed_t += int(ht)
		j.healed_d += int(hd)
		j.healed_s += int(hs)
		j.possible += int(know)
		if trial < CASES && j.lost > 0 && j.step % 4 == 0 {
			cs := Loss_Case{left_t = lt, left_d = ld, knowable = know}
			append(&cs.lost, ..order[:j.lost])
			append(&j.cases, cs)
		}
	}
}

// ---- wrong cells ----

ARMS :: 4 // the doubt of holotsugi (T law), vote by the T law, vote by the doubling laws, nearest sheet

@(rodata)
ARM_NAMES := [ARMS]string{"t_doubt", "t_vote", "doubling_vote", "nearest"}

Wrong_Ctx :: struct {
	c:    Creature,
	n:    int,
	T, D: dy.Laws,
	g:    ^dy.Grid, // nil above 1,024 cells
}

Wrong_Case :: struct {
	wrong:          [dynamic]i32,
	t_vote, d_vote: int, // 0 healed, 1 wrong sheet, 2 gave up
	d_rounds:       int,
}

Wrong_Job :: struct {
	ci, step, wrong: int,
	out:             [ARMS][3]int, // healed, wrong sheet, gave up (nearest: healed, wrong, tie)
	run:             [ARMS]bool,
	problems:        int,
	cases:           [dynamic]Wrong_Case,
}

// 0 healed, 1 sound but wrong, 2 gave up
judge_vote :: proc(f: ^dy.Flipper, cells, truth: []u8) -> (int, int) {
	sound, rounds := dy.vote(f, cells)
	if !sound { return 2, rounds }
	for c, i in cells { if c != truth[i] { return 1, rounds } }
	return 0, rounds
}

wrong_trials :: proc(c: Creature) -> int {
	n := c.w * c.h
	return 1000 if n <= 512 else 300 if n <= 2048 else 100
}

wrong_job :: proc(ctx: ^Wrong_Ctx, j: ^Wrong_Job, trials: int) {
	n := ctx.n
	ft, fd := dy.make_flipper(&ctx.T, n), dy.make_flipper(&ctx.D, n)
	defer { dy.free_flipper(&ft); dy.free_flipper(&fd) }
	truth, cells := make([]u8, n), make([]u8, n)
	defer { delete(truth); delete(cells) }
	order := make([]i32, n)
	defer delete(order)
	r := dy.Rng{u64(0x3A0E6) << 40 | u64(j.ci) << 16 | u64(j.step)}
	small := ctx.g != nil
	pp: dy.Peeler
	if small { pp = dy.make_peeler(&ctx.T) }
	defer if small { dy.free_peeler(&pp) }
	j.run = {small, true, true, small && ctx.g.k <= 16}
	for trial in 0 ..< trials {
		ok := dy.sow_big(&r, ctx.c.w, ctx.c.h, truth)
		j.problems += check(ok && !dy.breaks_any(&ctx.D, truth), "%s: a sown sheet is not legal", ctx.c.name)
		pick(&r, order, j.wrong)
		copy(cells, truth)
		for x in order[:j.wrong] { cells[x] ~= 1 }
		tv, _ := judge_vote(&ft, cells, truth)
		j.out[1][tv] += 1
		copy(cells, truth)
		for x in order[:j.wrong] { cells[x] ~= 1 }
		dv, rounds := judge_vote(&fd, cells, truth)
		j.out[2][dv] += 1
		if small {
			g := ctx.g
			t, s: dy.Set
			for x in 0 ..< n { if truth[x] != 0 { dy.put(&t, i32(x)) } }
			s = t
			for x in order[:j.wrong] { dy.flip(&s, x) }
			m, sound := dy.doubt(&pp, g, s)
			j.out[0][0 if sound && m == t else 1 if sound else 2] += 1
			if g.k <= 16 {
				v, clear := dy.recognise(g, &s)
				near := dy.sow(g, v)
				j.out[3][2 if !clear else 0 if near == t else 1] += 1
			}
		}
		if trial < CASES && j.wrong > 0 && j.step % 2 == 0 && n <= 2048 {
			cs := Wrong_Case{t_vote = tv, d_vote = dv, d_rounds = rounds}
			append(&cs.wrong, ..order[:j.wrong])
			append(&j.cases, cs)
		}
	}
	if j.wrong == 0 { j.problems += check(j.out[2][0] == trials && j.out[1][0] == trials, "%s: a sound sheet was changed", ctx.c.name) }
}

// ---- wrong cells placed on purpose ----

// The sheet grown from one lit cell is the lightest on this family (up to 32 x 16; beyond, the lightest known). Turning t of
// its cells makes the true sheet and the sheet plus this one t and D - t cells away: past D/2 even the best reader must err.
@(rodata)
ATTACK_EIGHTHS := [7]int{1, 2, 3, -1, 4, -2, 6} // t = D * e / 8; -1: D/2 - 1, -2: D/2 + 1

Attack_Job :: struct {
	ci, which, t, d: int,
	placed, random:  [3]int,
	problems:        int,
	cases:           [dynamic]Wrong_Case,
}

attack_job :: proc(ctx: ^Wrong_Ctx, j: ^Attack_Job, trials: int) {
	n := ctx.n
	fd := dy.make_flipper(&ctx.D, n)
	defer dy.free_flipper(&fd)
	truth, cells, seed := make([]u8, n), make([]u8, n), make([]u8, n)
	defer { delete(truth); delete(cells); delete(seed) }
	ok := dy.seed_sheet(ctx.c.w, ctx.c.h, seed)
	j.problems += check(ok && !dy.breaks_any(&ctx.D, seed), "%s: the seed sheet is not legal", ctx.c.name)
	support := make([dynamic]i32)
	defer delete(support)
	for v, x in seed { if v != 0 { append(&support, i32(x)) } }
	order := make([]i32, n)
	defer delete(order)
	sub := make([]i32, len(support))
	defer delete(sub)
	r := dy.Rng{u64(0xA77AC) << 40 | u64(j.ci) << 16 | u64(j.which)}
	for trial in 0 ..< trials {
		ok = dy.sow_big(&r, ctx.c.w, ctx.c.h, truth)
		pick(&r, sub, j.t)
		copy(cells, truth)
		for i in sub[:j.t] { cells[support[i]] ~= 1 }
		pv, rounds := judge_vote(&fd, cells, truth)
		j.placed[pv] += 1
		if trial < CASES && n <= 2048 {
			cs := Wrong_Case{d_vote = pv, d_rounds = rounds}
			for i in sub[:j.t] { append(&cs.wrong, support[i]) }
			append(&j.cases, cs)
		}
		pick(&r, order, j.t)
		copy(cells, truth)
		for x in order[:j.t] { cells[x] ~= 1 }
		rv, _ := judge_vote(&fd, cells, truth)
		j.random[rv] += 1
	}
}

// The fewest turned cells of the seed sheet that make the vote fail in some of `trials` tries, counting up from one.
Scan_Job :: struct {
	ci, fewest, d: int,
}

scan_job :: proc(ctx: ^Wrong_Ctx, j: ^Scan_Job, trials: int) {
	n := ctx.n
	fd := dy.make_flipper(&ctx.D, n)
	defer dy.free_flipper(&fd)
	cells, seed, zero := make([]u8, n), make([]u8, n), make([]u8, n)
	defer { delete(cells); delete(seed); delete(zero) }
	_ = dy.seed_sheet(ctx.c.w, ctx.c.h, seed)
	support := make([dynamic]i32)
	defer delete(support)
	for v, x in seed { if v != 0 { append(&support, i32(x)) } }
	j.d = len(support)
	sub := make([]i32, len(support))
	defer delete(sub)
	r := dy.Rng{u64(0x5CA7) << 40 | u64(j.ci)}
	j.fewest = -1
	for t in 1 ..= j.d / 2 + 1 {
		for _ in 0 ..< trials { // the vote depends only on the wrong cells, so the true sheet may be the empty one
			pick(&r, sub, t)
			copy(cells, zero)
			for i in sub[:t] { cells[support[i]] = 1 }
			if v, _ := judge_vote(&fd, cells, zero); v != 0 { j.fewest = t; return }
		}
	}
}

// ---- running them ----

Herd :: struct {
	next, total: int,
	work:        proc(h: ^Herd, i: int),
	data:        rawptr,
}

herd :: proc(h: ^Herd) {
	threads := make([]^thread.Thread, workers)
	defer delete(threads)
	for &t in threads {
		t = thread.create_and_start_with_poly_data(h, proc(h: ^Herd) {
			for {
				i := sync.atomic_add(&h.next, 1)
				if i >= h.total { return }
				h.work(h, i)
			}
		})
	}
	for t in threads { thread.join(t); thread.destroy(t) }
}

Everything :: struct {
	loss:    []Loss_Ctx,
	wrong:   []Wrong_Ctx,
	lj:      []Loss_Job,
	wj:      []Wrong_Job,
	aj:      []Attack_Job,
	sj:      []Scan_Job,
	quick:   bool,
}

curves :: proc(dir: string, quick: bool) -> (failed: int) {
	t0 := time.now()
	div := 10 if quick else 1
	E: Everything
	E.quick = quick
	E.loss = make([]Loss_Ctx, len(LOSS_CREATURES))
	for c, i in LOSS_CREATURES {
		ctx := &E.loss[i]
		ctx.g = dy.make_grid(c.w, c.h)
		ts, ds := dy.t_shape(), dy.doubling_shapes(c.w, c.h)
		ctx.T, ctx.D = dy.laws_of(c.w, c.h, ts[:]), dy.laws_of(c.w, c.h, ds[:])
		delete(ts); delete(ds)
		short := dy.short_laws(&ctx.g)
		ctx.short = len(short) <= SHORT_CAP
		if ctx.short { ctx.S = dy.make_laws(ctx.g.n, short[:]) }
		delete(short)
		for &b in ctx.g.basis {
			failed += check(dy.broken_count(&ctx.T, &b) == 0 && dy.broken_count(&ctx.D, &b) == 0 && (!ctx.short || dy.broken_count(&ctx.S, &b) == 0), "%s: a basis sheet breaks a law", c.name)
		}
	}
	E.lj = make([]Loss_Job, len(LOSS_CREATURES) * LOSS_STEPS)
	for &j, i in E.lj {
		j.ci, j.step = i / LOSS_STEPS, i % LOSS_STEPS
		j.lost = E.loss[j.ci].g.n * j.step / 32
	}
	h := Herd{total = len(E.lj), data = &E}
	h.work = proc(h: ^Herd, i: int) {
		E := (^Everything)(h.data)
		loss_job(&E.loss[E.lj[i].ci], &E.lj[i], LOSS_TRIALS / (10 if E.quick else 1))
	}
	herd(&h)
	fmt.printfln("lost cells: %.1f s", time.duration_seconds(time.since(t0)))

	E.wrong = make([]Wrong_Ctx, len(WRONG_CREATURES))
	for c, i in WRONG_CREATURES {
		ctx := &E.wrong[i]
		ctx.c, ctx.n = c, c.w * c.h
		ts, ds := dy.t_shape(), dy.doubling_shapes(c.w, c.h)
		ctx.T, ctx.D = dy.laws_of(c.w, c.h, ts[:]), dy.laws_of(c.w, c.h, ds[:])
		delete(ts); delete(ds)
		for &l in E.loss { if l.g.w == c.w && l.g.h == c.h { ctx.g = &l.g } }
	}
	E.wj = make([]Wrong_Job, len(WRONG_CREATURES) * WRONG_STEPS)
	for &j, i in E.wj {
		j.ci, j.step = i / WRONG_STEPS, i % WRONG_STEPS
		j.wrong = E.wrong[j.ci].n * j.step / 64
	}
	h = Herd{total = len(E.wj), data = &E}
	h.work = proc(h: ^Herd, i: int) {
		E := (^Everything)(h.data)
		j := &E.wj[i]
		wrong_job(&E.wrong[j.ci], j, wrong_trials(WRONG_CREATURES[j.ci]) / (10 if E.quick else 1))
	}
	herd(&h)
	fmt.printfln("wrong cells: %.1f s", time.duration_seconds(time.since(t0)))

	E.aj = make([]Attack_Job, len(WRONG_CREATURES) * len(ATTACK_EIGHTHS))
	seed := make([]u8, 128 * 64)
	defer delete(seed)
	for &j, i in E.aj {
		j.ci, j.which = i / len(ATTACK_EIGHTHS), i % len(ATTACK_EIGHTHS)
		c := WRONG_CREATURES[j.ci]
		_ = dy.seed_sheet(c.w, c.h, seed[:c.w * c.h])
		for v in seed[:c.w * c.h] { j.d += int(v) }
		e := ATTACK_EIGHTHS[j.which]
		j.t = j.d / 2 - 1 if e == -1 else j.d / 2 + 1 if e == -2 else j.d * e / 8
	}
	E.sj = make([]Scan_Job, 3) // the three smallest: 8x4, 16x8, 32x16
	for &j, i in E.sj { j.ci = i }
	h = Herd{total = len(E.aj) + len(E.sj), data = &E}
	h.work = proc(h: ^Herd, i: int) {
		E := (^Everything)(h.data)
		tries := 200 / (10 if E.quick else 1)
		if i < len(E.aj) {
			attack_job(&E.wrong[E.aj[i].ci], &E.aj[i], tries)
		} else {
			j := &E.sj[i - len(E.aj)]
			scan_job(&E.wrong[j.ci], j, tries)
		}
	}
	herd(&h)
	fmt.printfln("placed wrong cells: %.1f s", time.duration_seconds(time.since(t0)))

	// ---- write ----
	b := strings.builder_make()
	fmt.sbprint(&b, "{\"lost\":[")
	for c, ci in LOSS_CREATURES {
		ctx := &E.loss[ci]
		fmt.sbprintf(&b, "%s{{\"creature\":\"%s\",\"n\":%d,\"k\":%d,\"trials\":%d,\"t_laws\":%d,\"doubling_laws\":%d,\"short_laws\":%d,\"steps\":[",
			"" if ci == 0 else ",\n", c.name, ctx.g.n, ctx.g.k, LOSS_TRIALS / div, len(ctx.T.law), len(ctx.D.law), len(ctx.S.law) if ctx.short else -1)
		for s in 0 ..< LOSS_STEPS {
			j := &E.lj[ci * LOSS_STEPS + s]
			failed += j.problems
			fmt.sbprintf(&b, "%s[%d,%d,%d,%d,%d]", "" if s == 0 else ",", j.lost, j.healed_t, j.healed_d, j.healed_s if ctx.short else -1, j.possible)
		}
		fmt.sbprint(&b, "]}")
	}
	fmt.sbprint(&b, "],\n\"lost_columns\":[\"lost\",\"healed_t\",\"healed_doubling\",\"healed_short\",\"possible\"],\n\"wrong\":[")
	for c, ci in WRONG_CREATURES {
		ctx := &E.wrong[ci]
		fmt.sbprintf(&b, "%s{{\"creature\":\"%s\",\"n\":%d,\"trials\":%d,\"t_laws_per_cell\":%d,\"doubling_laws_per_cell\":%d,\"reach\":%d,\"steps\":[",
			"" if ci == 0 else ",\n", c.name, ctx.n, wrong_trials(c) / div, ctx.T.most, ctx.D.most, dy.reach(c.w, c.h, ctx.D.law))
		for s in 0 ..< WRONG_STEPS {
			j := &E.wj[ci * WRONG_STEPS + s]
			failed += j.problems
			fmt.sbprintf(&b, "%s{{\"wrong\":%d", "" if s == 0 else ",", j.wrong)
			for a in 0 ..< ARMS { if j.run[a] { fmt.sbprintf(&b, ",\"%s\":[%d,%d,%d]", ARM_NAMES[a], j.out[a][0], j.out[a][1], j.out[a][2]) } }
			fmt.sbprint(&b, "}")
		}
		fmt.sbprint(&b, "]}")
	}
	fmt.sbprint(&b, "],\n\"wrong_columns\":\"healed, sound but wrong, gave up (nearest: healed, wrong, tie)\",\n\"placed\":[")
	for &j, i in E.aj {
		failed += j.problems
		fmt.sbprintf(&b, "%s{{\"creature\":\"%s\",\"seed_weight\":%d,\"turned\":%d,\"placed\":[%d,%d,%d],\"random\":[%d,%d,%d]}",
			"" if i == 0 else ",\n", WRONG_CREATURES[j.ci].name, j.d, j.t, j.placed[0], j.placed[1], j.placed[2], j.random[0], j.random[1], j.random[2])
	}
	fmt.sbprint(&b, "],\n\"fewest_placed_that_beat_the_vote\":[")
	for j, i in E.sj {
		fmt.sbprintf(&b, "%s{{\"creature\":\"%s\",\"seed_weight\":%d,\"fewest\":%d,\"tries_per_count\":%d}", "" if i == 0 else ",", WRONG_CREATURES[j.ci].name, j.d, j.fewest, 200 / div)
	}
	fmt.sbprint(&b, "]}\n")
	write(dir, "curves.json", &b)

	b = strings.builder_make()
	fmt.sbprint(&b, "{\"lost\":[")
	first := true
	for &j in E.lj {
		for &cs in j.cases {
			fmt.sbprintf(&b, "%s{{\"creature\":\"%s\",\"lost\":%v,\"left_t\":%d,\"left_doubling\":%d,\"knowable\":%v}",
				"" if first else ",\n", LOSS_CREATURES[j.ci].name, cs.lost[:], cs.left_t, cs.left_d, cs.knowable)
			first = false
		}
	}
	fmt.sbprint(&b, "],\n\"wrong\":[")
	first = true
	write_case :: proc(b: ^strings.Builder, first: ^bool, name: string, cs: ^Wrong_Case, t_vote: bool) {
		fmt.sbprintf(b, "%s{{\"creature\":\"%s\",\"wrong\":%v,\"doubling_vote\":%d,\"rounds\":%d", "" if first^ else ",\n", name, cs.wrong[:], cs.d_vote, cs.d_rounds)
		if t_vote { fmt.sbprintf(b, ",\"t_vote\":%d", cs.t_vote) }
		fmt.sbprint(b, "}")
		first^ = false
	}
	for &j in E.wj { for &cs in j.cases { write_case(&b, &first, WRONG_CREATURES[j.ci].name, &cs, true) } }
	for &j in E.aj { for &cs in j.cases { write_case(&b, &first, WRONG_CREATURES[j.ci].name, &cs, false) } }
	fmt.sbprint(&b, "]}\n")
	write(dir, "cases.json", &b)
	fmt.printfln("curves: %d + %d creatures, %.1f s", len(LOSS_CREATURES), len(WRONG_CREATURES), time.duration_seconds(time.since(t0)))
	return
}
