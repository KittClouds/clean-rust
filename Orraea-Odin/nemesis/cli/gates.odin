package main

import cold "../cold"
import nm "../src"
import "core:fmt"
import "core:mem"
import "core:os"
import "core:slice"
import "core:strings"

GATES :: 7

GATE_NAMES := [GATES]string {
	"NM-G0 determinism and memory", "NM-G1 the 8-bit machine", "NM-G2 targets against their sealed scores", "NM-G3 the census leaves nothing out",
	"NM-G4 controls", "NM-G5 the hunts", "NM-G6 receipts and snapshot",
}

Report :: struct {
	checks, failures: [GATES]int,
	first:            [GATES]string,
	lines:            strings.Builder, // hunts
	facts:            strings.Builder,
	chain:            nm.Chain,
	receipts:         [dynamic]nm.Nemesis_Receipt_64,
	count:            int,
	quick:            bool,
}

check :: proc(r: ^Report, g: int, ok: bool, what: string) {
	r.checks[g] += 1
	if ok { return }
	r.failures[g] += 1
	if r.first[g] == "" { r.first[g] = what }
}

fact :: proc(r: ^Report, name: string, values: ..i64) {
	fmt.sbprintf(&r.facts, "%s\n  \"%s\": [", "," if r.count != 0 else "", name)
	for v, i in values { fmt.sbprintf(&r.facts, ", %d" if i != 0 else "%d", v) }
	strings.write_string(&r.facts, "]")
	r.count += 1
}

run_gates :: proc(dir: string, track: ^mem.Tracking_Allocator, quick: bool) -> int {
	r := Report{quick = quick, chain = cold.start(SEED)}
	strings.builder_init(&r.facts)
	strings.builder_init(&r.lines)
	defer strings.builder_destroy(&r.facts)
	defer strings.builder_destroy(&r.lines)
	defer delete(r.receipts)
	gate_1(&r)
	gate_2(&r)
	gate_0(&r, track)
	for game in nm.Game {
		c := take_census(game, 3 if quick else 4)
		fact(&r, fmt.tprintf("census.%v.programs", game), i64(c.tried[1]), i64(c.tried[2]), i64(c.tried[3]), i64(c.tried[4]))
		fact(&r, fmt.tprintf("census.%v.functions", game), i64(c.functions[1]), i64(c.functions[2]), i64(c.functions[3]), i64(c.functions[4]))
		fact(&r, fmt.tprintf("census.%v.machines", game), i64(c.new[1]), i64(c.new[2]), i64(c.new[3]), i64(c.new[4]))
		gate_3(&r, &c)
		if game == .PARITY { gate_4(&r, &c) }
		gate_5(&r, &c)
		census_delete(&c)
	}
	gate_6(&r)

	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	strings.write_string(&b, "{\n \"gates\": [")
	bad, total := 0, 0
	for name, g in GATE_NAMES {
		fmt.sbprintf(&b, "%s\n  {{\"gate\": \"%s\", \"checks\": %d, \"failures\": %d, \"first_failure\": %q}}", "," if g != 0 else "", name, r.checks[g], r.failures[g], r.first[g])
		if r.failures[g] != 0 { fmt.printfln("%s: %d of %d checks failed, first: %s", name, r.failures[g], r.checks[g], r.first[g]) }
		bad += int(r.failures[g] != 0 || r.checks[g] == 0)
		total += r.checks[g]
	}
	fmt.sbprintf(&b, "\n ],\n \"hunts\": [%s\n ],\n \"facts\": {{%s\n }}\n}}\n", strings.to_string(r.lines), strings.to_string(r.facts))
	if os.write_entire_file(fmt.tprintf("%s/nemesis_run_raw.json", dir), b.buf[:]) != nil { return 2 }
	fmt.printfln("GATES_FAILED=%d CHECKS=%d HUNTS=%d FACTS=%d", bad, total, len(r.receipts), r.count)
	return 0 if bad == 0 else 1
}

SEED :: 20261224

gate_0 :: proc(r: ^Report, track: ^mem.Tracking_Allocator) {
	check(r, 0, size_of(nm.Nemesis_Receipt_64) == 64, "receipt layout")
	b, block := new(nm.Bench), make([]nm.Block, 1)
	defer free(b)
	defer delete(block)
	nm.bench_start(b)
	rng := nm.Rng{3}
	before := track.total_allocation_count
	nm.fill(&block[0], &rng, .PARITY, 20, 50)
	p, _ := nm.decode(FADE)
	first := nm.play(b, p, block, 0)
	alike := true
	for i in 0 ..< 10_000 { alike &&= nm.play(b, p, block, 6000 if i % 64 != 0 else 0) == (first if i % 64 == 0 else -1) }
	check(r, 0, alike, "a fight went differently the second time")
	check(r, 0, track.total_allocation_count == before, "a hot call allocated")
	fact(r, "hot_calls", 10_000, i64(track.total_allocation_count - before))
}

// Every operation on every pair of bytes, against ordinary wide arithmetic.
gate_1 :: proc(r: ^Report) {
	for op in nm.Op {
		for x in -128 ..< 128 {
			for y in -128 ..< 128 {
				want := 0
				switch op {
				case .ADD:
					want = clamp(x + y, -128, 127)
				case .SUB:
					want = clamp(x - y, -128, 127)
				case .XOR:
					want = x ~ y
				case .MIN:
					want = min(x, y)
				case .MAX:
					want = max(x, y)
				case .SAR1, .SAR2, .SAR3, .SAR4:
					want = x >> uint(int(op) - int(nm.Op.SAR1) + 1)
				}
				check(r, 1, int(nm.apply_one(op, i8(x), i8(y))) == want, "an operation")
			}
		}
	}
}

SEALED := [?]struct {
	target: nm.Target,
	dwell:  int,
	hits:   [10]int,
} {
	{.QST_V2, 20, {20000, 19892, 19678, 19371, 18615, 17138, 13763, 7291, 3171, 1766}},
	{.FADING_SUM, 20, {18200, 18213, 18256, 18210, 18154, 17666, 15448, 10275, 4887, 1917}},
	{.QST_V2, 50, {20000, 19965, 19897, 19768, 19492, 18783, 17350, 14031, 7137, 2115}},
	{.FADING_SUM, 50, {19400, 19394, 19408, 19381, 19337, 18968, 16814, 11169, 5429, 1939}},
	{.QST_V2, 200, {20000, 19999, 19999, 19967, 19879, 19703, 19198, 17962, 12495, 3131}},
	{.FADING_SUM, 200, {20000, 19999, 19999, 19981, 19955, 19733, 17648, 11974, 5169, 2052}},
	{.TWO_STRIKES, 10, {18100, 17859, 17615, 17265, 17025, 16596, 16121, 15610, 14772, 14034}},
	{.RESERVOIR, 10, {16200, 16320, 16356, 16271, 16305, 16069, 15673, 15238, 14565, 13842}},
	{.LAST_SEEN, 10, {20000, 18954, 18005, 16911, 16018, 15016, 13984, 13116, 11953, 11124}},
	{.TWO_STRIKES, 50, {19700, 19652, 19580, 19452, 19307, 19244, 18945, 18716, 18288, 17717}},
	{.RESERVOIR, 50, {19400, 19389, 19363, 19330, 19248, 19152, 18929, 18578, 17997, 17261}},
	{.LAST_SEEN, 50, {20000, 18949, 18012, 16962, 15939, 14999, 13981, 13062, 11988, 10978}},
	{.TWO_STRIKES, 200, {20000, 19984, 19942, 19924, 19813, 19631, 19484, 19195, 18798, 18276}},
	{.RESERVOIR, 200, {20000, 19990, 19969, 19949, 19880, 19763, 19535, 19244, 18672, 17855}},
	{.LAST_SEEN, 200, {20000, 18950, 17991, 17037, 16060, 15037, 14005, 12963, 12042, 10979}},
}

// 100 episodes from the seeds of QST-V2 must give the hits in its sealed receipt.
gate_2 :: proc(r: ^Report) {
	blocks, each := make([]nm.Block, 4), make([]i32, 128)
	defer delete(blocks)
	defer delete(each)
	for s in SEALED {
		for want, i in s.hits {
			pct := 5 * i
			one_hot := s.target >= .TWO_STRIKES
			rng := nm.Rng{0xF1A1_0000 + u64(1 if one_hot else 16_000) + u64(s.dwell) * 100_000 + u64(pct)}
			for &b in blocks { nm.fill(&b, &rng, .ONE_HOT if one_hot else .PARITY, u32(pct), s.dwell) }
			nm.play_target(s.target, blocks, each)
			got := 0
			for e in each[:100] { got += int(e) }
			check(r, 2, got == want, "a target does not score as its own package says")
		}
	}
}

random_program :: proc(rng: ^nm.Rng, steps: int) -> (p: nm.Program) {
	p.n = steps
	for i in 0 ..< steps {
		s := nm.Step{nm.Op(nm.below(rng, len(nm.Op))), u8(nm.below(rng, u32(nm.LEAVES + i))), u8(nm.below(rng, u32(nm.LEAVES + i)))}
		if s.op >= .SAR1 { s.b = 0 }
		p.steps[i] = s
	}
	return
}

// Programs written at random, with all the waste the walk leaves out, must each be covered: the function is a leaf or its
// machine is in the census, and the program kept for that machine scores the same.
gate_3 :: proc(r: ^Report, c: ^Census) {
	w, b, block := new(nm.Work), new(nm.Bench), make([]nm.Block, 1)
	defer free(w)
	defer free(b)
	defer delete(block)
	nm.work_start(w, c.d, nil)
	nm.bench_start(b)
	rng := nm.Rng{u64(c.game) + 11}
	nm.fill(&block[0], &rng, c.game, 25, 50)
	leaf_machines: [nm.LEAVES]u64
	for &m, i in leaf_machines { m, _ = nm.machine_print(&w.value[i], &c.d) }
	leaves := 0
	for i in 0 ..< 200_000 {
		p := random_program(&rng, 1 + i % (3 if r.quick else 4))
		t := nm.program_table(w, p)
		f := nm.fingerprint(t, c.d.n * 8)
		is_leaf := false
		for l in w.print[:nm.LEAVES] { is_leaf ||= f == l }
		if is_leaf {
			leaves += 1
			continue
		}
		m, _ := nm.machine_print(t, &c.d)
		code := nm.census_find(c.slots, m)
		check(r, 3, code != 0 && length_of(code) <= p.n, "a program the census does not know")
		if i % 50 == 0 && code != 0 {
			q, _ := nm.decode(code)
			check(r, 3, nm.play(b, p, block, 0) == nm.play(b, q, block, 0), "one machine, two scores")
		}
	}
	check(r, 3, leaves < 150_000, "too few real programs")
	fact(r, fmt.tprintf("random_programs.%v", c.game), 200_000, i64(leaves))

	// Dropping hopeless programs early must not change the best 64.
	codes := c.codes[:c.new[1] + c.new[2]]
	all := make([]Scored, len(codes))
	defer delete(all)
	for code, i in codes {
		p, _ := nm.decode(code)
		all[i] = {nm.play(b, p, block, 0), code}
	}
	slice.sort_by(all, better)
	// Best first, so that the lowest places are filled at once and nothing later can stand in for them; then worst first,
	// so that the winner is the very last program; then in the order of the hunts.
	order := make([]u64, len(codes))
	defer delete(order)
	for round in 0 ..< 3 {
		for s, i in all { order[i if round == 0 else len(all) - 1 - i] = s.code }
		top := best_of(order if round < 2 else codes, block)
		for t, i in top { check(r, 3, t == all[i] || (t.hits == 0 && all[i].hits == 0), "the best 64 are not the best 64") }
	}
}

FADE :: 0x3_001_700_1AB_000

gate_4 :: proc(r: ^Report, c: ^Census) {
	// The known weakness: at 30 % the fading sum beats QST-V2. Nothing here tells the search about it.
	h := run_hunt(r, c, {.PARITY, .QST_V2, 30, 50, 3, 3, 32, 0})
	w := new(nm.Work)
	defer free(w)
	nm.work_start(w, c.d, nil)
	p, _ := nm.decode(FADE)
	fade, _ := nm.machine_print(nm.program_table(w, p), &c.d)
	p, _ = nm.decode(h.receipt.champion)
	found, _ := nm.machine_print(nm.program_table(w, p), &c.d)
	check(r, 4, found == fade && h.receipt.verdict == .DEFEATED, "the fading sum was not found again")
	// Pure noise: half of the signs wrong says nothing about the key, so nobody may win.
	h = run_hunt(r, c, {.PARITY, .QST_V2, 50, 50, 3, 1, 32, 0})
	check(r, 4, h.receipt.verdict != .DEFEATED, "a victory over nothing")
	check(r, 4, abs(int(h.receipt.final_hits) - 204_800 / 16) < 1500, "more than chance in pure noise")
}

// Runs a hunt on the report's chain and writes everything down for the independent checker.
run_hunt :: proc(r: ^Report, c: ^Census, q: nm.Request) -> Hunt_Result {
	h := hunt(c, q, &r.chain)
	x := h.receipt
	append(&r.receipts, x)
	b := &r.lines
	fmt.sbprintf(b, "%s\n  {{\"game\": \"%v\", \"target\": \"%v\", \"noise\": %d, \"dwell\": %d, \"steps\": %d, \"search_blocks\": %d, \"final_blocks\": %d,", "," if len(r.receipts) > 1 else "", q.game, q.target, q.noise, q.dwell, q.steps, q.search, q.finals)
	fmt.sbprintf(b, "\n   \"verdict\": \"%v\", \"machines\": %d, \"search\": [%d, %d], \"final\": [%d, %d], \"rivals\": %d, \"champion\": %d, \"program\": \"%s\", \"epoch\": %d, \"root\": %d,", x.verdict, x.machines, x.search_hits, x.search_bar, x.final_hits, x.final_bar, x.rivals, x.champion, print_program(x.champion), x.epoch, x.root)
	strings.write_string(b, "\n   \"by_size\": [")
	for s, n in h.by_size {
		if n == 0 || s.code == 0 { continue }
		fmt.sbprintf(b, "%s\n    {{\"steps\": %d, \"code\": %d, \"program\": \"%s\", \"search\": %d, \"final\": %d, \"clearly_better\": %v}}", "," if n > 1 else "", n, s.code, print_program(s.code), s.search_hits, s.final_hits, s.clear)
	}
	fmt.sbprintf(b, "],\n   \"ticks_per_level\": %d, \"per_level\": [", h.each_ticks)
	for l, i in h.per_level[:nm.levels_of(q)] { fmt.sbprintf(b, "%s[%d, %d]", ", " if i != 0 else "", l[0], l[1]) }
	strings.write_string(b, "]}")
	fmt.printfln("%-8v %-13v %4s %d steps: %-13v %6d against %6d   %s", q.game, q.target, "all" if q.noise == nm.ALL_LEVELS else fmt.tprintf("%d%%", q.noise), q.steps, x.verdict, x.final_hits, x.final_bar, print_program(x.champion))
	return h
}

gate_5 :: proc(r: ^Report, c: ^Census) {
	// Signed rivals know more than QST-V2 does, so the fair target there is the same rule with the sign kept.
	TARGETS := [nm.Game]nm.Target{.PARITY = .QST_V2, .SIGNED = .QST_V2_SIGNED, .ONE_HOT = .TWO_STRIKES}
	target := TARGETS[c.game]
	steps := u8(3 if r.quick else 4)
	all := run_hunt(r, c, {c.game, target, nm.ALL_LEVELS, 50, steps, 1, 4, 0})
	check(r, 5, all.receipt.verdict != .REFUSED, "hunt refused")
	// The champion away from home: other times between changes than the one it was found on.
	p, _ := nm.decode(all.receipt.champion)
	b := new(nm.Bench)
	defer free(b)
	nm.bench_start(b)
	for dwell in ([2]u8{20, 200}) {
		q := all.receipt.request
		q.dwell = dwell
		blocks := part_blocks(q, .FINAL)
		defer delete(blocks)
		fact(r, fmt.tprintf("away.%v.dwell%d", c.game, dwell), i64(nm.play(b, p, blocks, 0)), i64(nm.play_target(target, blocks)))
	}
	if c.game == .SIGNED {
		blocks := part_blocks(all.receipt.request, .FINAL)
		defer delete(blocks)
		fact(r, "signed.plain_v2_on_the_final_streams", i64(nm.play_target(.QST_V2, blocks)))
		return
	}
	for noise in (c.game == .PARITY ? [3]u8{10, 20, 35} : [3]u8{5, 25, 45}) {
		h := run_hunt(r, c, {c.game, target, noise, 50, steps, 3, 32, 0})
		check(r, 5, h.receipt.verdict != .REFUSED, "hunt refused")
	}
}

gate_6 :: proc(r: ^Report) {
	image := make([]u8, cold.snapshot_bytes(len(r.receipts)))
	defer delete(image)
	check(r, 6, cold.encode(SEED, r.chain, r.receipts[:], image), "snapshot")
	back, fault := cold.decode(image)
	check(r, 6, fault == .NONE && back == r.chain, "snapshot comes back and every fight ends the same way")
	sum := u64(0)
	for x in image { sum = nm.mix(sum, u64(x)) }
	fact(r, "snapshot", i64(len(image)), i64(sum))

	raw := transmute([64]u8)r.receipts[0]
	start := cold.start(SEED)
	for bit in 0 ..< 512 {
		if bit / 64 == 6 { continue } // the root itself
		copy := raw
		copy[bit / 8] ~= 1 << uint(bit % 8)
		changed := transmute(nm.Nemesis_Receipt_64)copy
		check(r, 6, nm.receipt_root(&changed, start.root) != r.receipts[0].root, "a changed field keeps the root")
	}

	// Forgeries with a chain and digest that fit. The last two rest on the hunt alone and get through; the README says so.
	c := take_census(.ONE_HOT, 2)
	defer census_delete(&c)
	chain: nm.Chain
	honest := hunt(&c, {.ONE_HOT, .TWO_STRIKES, 20, 50, 2, 1, 1, 0}, &chain).receipt
	caught, passed := 0, 0
	for kind in 0 ..< 10 {
		f := honest
		switch kind {
		case 0:
			f.champion = c.codes[0]
		case 1:
			f.final_hits += 1
		case 2:
			f.final_bar -= 1
		case 3:
			f.search_bar -= 1
		case 4:
			f.verdict = .DEFEATED
		case 5:
			f.search_hits = 1
		case 6:
			f.request.finals = 2
		case 7:
			f.rivals = 3
		case 8:
			f.machines += 1
		case 9:
			f.search_hits += 1
		}
		forged := cold.start(1)
		nm.seal(&f, &forged)
		small: [32 + 64 + 32]u8
		cold.encode(1, forged, {f}, small[:])
		_, fault = cold.decode(small[:])
		if kind < 8 {
			check(r, 6, fault == .REPLAY, "a forged fight")
			caught += int(fault == .REPLAY)
		} else {
			passed += int(fault == .NONE)
		}
	}
	fact(r, "forgeries_caught_and_passed", i64(caught), i64(passed))
}
