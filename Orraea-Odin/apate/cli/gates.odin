package main

import cold "../cold"
import ap "../src"
import q3 "../../qst-v3/src"
import "core:fmt"
import "core:mem"
import "core:os"
import "core:slice"
import "core:strings"
import "core:sync"
import "core:thread"

GATES :: 7
THREADS :: 8

GATE_NAMES := [GATES]string {
	"AP-G0 determinism and memory", "AP-G1 the shares fit and nobody can promise more", "AP-G2 the promise holds on every tick", "AP-G3 the liar against every attack there is",
	"AP-G4 the price of a wrong answer", "AP-G5 ordinary noise", "AP-G6 receipts and snapshot",
}

SEED :: u64(0xA9A7_E000) // the window was chosen on other streams

Report :: struct {
	checks, failures: [GATES]int,
	first:            [GATES]string,
	facts:            strings.Builder,
	count:            int,
	quick:            bool,
	chain:            ap.Chain,
	attacks:          [dynamic]ap.Attack,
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
	r := Report{quick = quick, chain = cold.start()}
	strings.builder_init(&r.facts)
	defer strings.builder_destroy(&r.facts)
	defer delete(r.attacks)
	gate_0(&r, track)
	gate_1(&r)
	gate_2(&r)
	gate_3(&r)
	gate_4(&r)
	gate_5(&r)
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
	fmt.sbprintf(&b, "\n ],\n \"facts\": {{%s\n }},\n \"attacks\": [", strings.to_string(r.facts))
	for &a, i in r.attacks {
		x := a.receipt
		fmt.sbprintf(&b, "%s\n  {{\"kind\": \"%v\", \"seed\": %d, \"dwell\": %d, \"purse\": %d, \"spent\": %d, \"wrong\": %d, \"root\": %d, \"lies\": \"", "," if i != 0 else "", x.kind, x.seed, x.dwell, x.purse, x.spent, x.wrong, x.root)
		for lie in a.lies { fmt.sbprintf(&b, "%04x", lie) }
		strings.write_string(&b, "\"}")
	}
	strings.write_string(&b, "\n ]\n}\n")
	if os.write_entire_file(fmt.tprintf("%s/apate_run_raw.json", dir), b.buf[:]) != nil { return 2 }
	fmt.printfln("GATES_FAILED=%d CHECKS=%d ATTACKS=%d FACTS=%d", bad, total, len(r.attacks), r.count)
	return 0 if bad == 0 else 1
}

// Runs f on every job, a few at a time; the jobs are independent, so the order does not show.
in_parallel :: proc(jobs: []$J, f: proc(j: ^J)) {
	Shared :: struct {
		jobs: []J,
		f:    proc(j: ^J),
		next: int,
	}
	s := Shared{jobs, f, 0}
	threads: [THREADS]^thread.Thread
	for &t in threads {
		t = thread.create_and_start_with_poly_data(&s, proc(s: ^Shared) {
			for {
				i := sync.atomic_add(&s.next, 1)
				if i >= len(s.jobs) { return }
				s.f(&s.jobs[i])
			}
		})
	}
	for t in threads {
		thread.join(t)
		thread.destroy(t)
	}
}

random_mask :: proc(rng: ^q3.Rng, key: u16, pct: u32) -> u16 {
	mask := ap.walsh(key)
	for b in uint(0) ..< 16 { if q3.chance(rng, pct) { mask ~= 1 << b } }
	return mask
}

gate_0 :: proc(r: ^Report, track: ^mem.Tracking_Allocator) {
	check(r, 0, size_of(ap.Receipt_64) == 64, "receipt layout")
	before := track.total_allocation_count
	sums: [2]u64
	for &sum in sums {
		for kind in ap.Kind {
			rng := q3.Rng{6}
			s: ap.State
			for t in 0 ..< 10_000 {
				key := ap.track(&s, kind, random_mask(&rng, u16(t / 50 % 15 + 1), 25))
				sum = q3.mix(sum, u64(key) << 32 | u64(ap.wrong_sides(&s, kind, key, 3)))
			}
		}
	}
	check(r, 0, sums[0] == sums[1], "the same input gave another answer")
	check(r, 0, track.total_allocation_count == before, "a hot call allocated")
	fact(r, "hot_calls", 160_000, i64(track.total_allocation_count - before), i64(sums[0]))
}

gate_1 :: proc(r: ^Report) {
	largest: [ap.Kind]int
	lowest := [ap.Kind][2]int{.SHIELD = {99, 1}, .SHIELD_KNOWN = {99, 1}, .NEAREST = {}, .CLIPPED = {}, .V2 = {}, .V2_SIGNED = {}, .V3 = {}, .V3_KNOWN = {}}
	for kind in ([2]ap.Kind{.SHIELD, .SHIELD_KNOWN}) {
		for m in 0 ..< 65536 {
			// One mask all through the window.
			count: [16]u16
			far: [32]int
			for &c, k in count {
				d := ap.weight(u16(m) ~ ap.walsh(u16(k)))
				c = u16(d * ap.WINDOW)
				far[k], far[k + 16] = d, 16 - d
			}
			_, all := ap.shares(kind, &count)
			largest[kind] = max(largest[kind], all)
			check(r, 1, all <= ap.DIE, "the shares do not fit on the die")
			// If this mask is shown all the time and any of n guesses may be the truth, a tracker is wrong on n - 1 of n
			// ticks, summed over the truths, and the liar has paid the sum of the distances for it: nobody can promise more.
			guesses := far[:32 if kind == .SHIELD else 16]
			slice.sort(guesses)
			sum := guesses[0]
			for d, i in guesses[1:] {
				sum += d
				if sum * lowest[kind][1] < lowest[kind][0] * (i + 1) { lowest[kind] = {sum, i + 1} }
			}
		}
		fact(r, fmt.tprintf("fit.%v", kind), i64(largest[kind]), i64(ap.DIE), i64(lowest[kind][0]), i64(lowest[kind][1]))
	}
	check(r, 1, lowest[.SHIELD][0] * 3 == lowest[.SHIELD][1] * 16, "the limit for either sign is not 16/3")
	check(r, 1, lowest[.SHIELD_KNOWN][0] == lowest[.SHIELD_KNOWN][1] * 6, "the limit for a known sign is not 6")

	// The mask that proves it, against every tracker: each of the four truths in turn.
	for kind in ap.Kind {
		truths := [4]u16{5, 3, 9, 15} // three as they are, one with all signs turned
		mask := ap.walsh(5) ~ (ap.walsh(6) & ap.walsh(12))
		wrong, signs := 0, 0
		for truth in truths {
			s: ap.State
			d := ap.weight(mask ~ ap.walsh(truth))
			signs += min(d, 16 - d) * ap.TICKS
			for _ in 0 ..< ap.TICKS {
				key := ap.track(&s, kind, mask)
				wrong += ap.wrong_sides(&s, kind, key, truth)
			}
		}
		check(r, 1, signs == 16 * ap.TICKS && wrong >= 3 * ap.TICKS * ap.DIE, "a tracker saw through a mask that says nothing")
		fact(r, fmt.tprintf("four_ways.%v", kind), i64(signs), i64(wrong))
	}
}

gate_2 :: proc(r: ^Report) {
	rng := q3.Rng{SEED + 2}
	thrown := 0
	for kind in ([2]ap.Kind{.SHIELD, .SHIELD_KNOWN}) {
		each := 9 if kind == .SHIELD else 8
		s: ap.State
		past: [ap.WINDOW]u16
		tight := 0
		for t in 0 ..< 200_000 {
			if t % 100 == 0 { s = {} }
			mask := u16(q3.next(&rng)) if t % 5 == 0 else random_mask(&rng, u16(t / 40 % 16), u32(t / 1000 % 50))
			if t % 100 == 0 { past = mask }
			past[t % ap.WINDOW] = mask
			behind := ap.track(&s, kind, mask)
			_, all := ap.shares(kind, &s.count)
			check(r, 2, all <= ap.DIE, "the shares do not fit over a window")
			truth := u16(q3.below(&rng, 16))
			missed, missed_turned := 0, 0
			for p in past {
				missed += ap.weight(p ~ ap.walsh(truth))
				missed_turned += 16 - ap.weight(p ~ ap.walsh(truth))
			}
			if kind == .SHIELD { missed = min(missed, missed_turned) }
			wrong := ap.wrong_sides(&s, kind, behind, truth)
			check(r, 2, wrong <= each * missed, "a wrong answer was cheaper than promised")
			tight += int(wrong == each * missed && missed > 0)
			if t % 100 == 99 { // the die itself, all sides
				got := 0
				for side in 0 ..< ap.DIE { got += int(ap.throw(kind, &s.count, behind, side) != truth) }
				check(r, 2, got == wrong, "the die does not fall as it was counted")
				thrown += ap.DIE
			}
		}
		check(r, 2, tight > 0, "the promise is never needed")
		fact(r, fmt.tprintf("promise.%v", kind), 200_000, i64(tight))
	}
	fact(r, "thrown", i64(thrown))
}

desk_make :: proc(purse, ticks: int) -> (d: ap.Desk) {
	d.purse = purse
	for &l in d.layers { l = make([]ap.Node, (purse + 1) * ap.SLOTS) }
	d.steps = make([]ap.Step, ticks * (purse + 1) * ap.SLOTS)
	return
}

desk_delete :: proc(d: ^ap.Desk) {
	for l in d.layers { delete(l) }
	delete(d.steps)
}

Small :: struct {
	kind:         ap.Kind,
	change:       bool,
	ticks, purse: int,
	order:        []u16,
	exact, liar:  [9]i32,
}

gate_3 :: proc(r: ^Report) {
	order := make([]u16, 65536)
	defer delete(order)
	for &m, i in order { m = u16(i) }
	slice.sort_by(order, proc(a, b: u16) -> bool { return ap.weight(a) < ap.weight(b) || (ap.weight(a) == ap.weight(b) && a < b) })
	jobs: [dynamic]Small
	defer delete(jobs)
	SHAPES := [3][2]int{{2, 8}, {3, 5}, {4, 4}} // ticks and signs
	for kind in ap.Kind {
		for change in ([2]bool{false, true}) {
			for shape in SHAPES { append(&jobs, Small{kind = kind, change = change, ticks = shape[0], purse = 6 if r.quick && shape[1] == 8 else shape[1], order = order}) }
		}
	}
	in_parallel(jobs[:], proc(j: ^Small) {
		s: ap.State
		for _ in 0 ..< 20 { ap.track(&s, j.kind, ap.walsh(6)) }
		keys: [4]u8 = 11 if j.change else 6
		ap.exhaust(&s, j.kind, keys[:j.ticks], 0, 0, j.order, j.exact[:j.purse + 1])
		for i in 1 ..= j.purse { j.exact[i] = max(j.exact[i], j.exact[i - 1]) }
		d := desk_make(j.purse, j.ticks)
		defer desk_delete(&d)
		ap.scheme(&d, j.kind, s, keys[:j.ticks], j.liar[:j.purse + 1])
	})
	for &j in jobs {
		check(r, 3, j.exact == j.liar, "the liar missed a better attack")
		values: [9]i64
		for v, i in j.exact { values[i] = i64(v) }
		fact(r, fmt.tprintf("small.%v.%s.ticks%d", j.kind, "change" if j.change else "calm", j.ticks), ..values[:j.purse + 1])
	}
}

PURSES := [8]int{16, 40, 80, 160, 320, 480, 640, 800}

// What the liar bought in the first episode when this was written. It may get better, not worse.
AS_GOOD_AS := [ap.Kind][4]i32 {
	.NEAREST      = {768, 1920, 3840, 7680},
	.CLIPPED      = {1728, 2880, 4800, 8640},
	.V2           = {1152, 2304, 4416, 8448},
	.V2_SIGNED    = {1152, 2304, 4416, 9024},
	.V3           = {768, 2112, 4032, 7872},
	.V3_KNOWN     = {768, 2112, 4032, 7872},
	.SHIELD       = {1212, 2094, 3543, 6474},
	.SHIELD_KNOWN = {1264, 2096, 3424, 6048},
}

Hunt :: struct {
	kind:    ap.Kind,
	seed:    u64,
	dwell:   int,
	purse:   int,
	bought:  [801]i32,
	attacks: [len(PURSES)]ap.Attack,
	chance:  [len(PURSES)]int, // sides lost to the same number of signs placed at random, 200 times
}

gate_4 :: proc(r: ^Report) {
	jobs: [dynamic]Hunt
	defer delete(jobs)
	EPISODES := [4]int{50, 50, 20, 200}
	for dwell, i in EPISODES {
		if r.quick && i > 0 { break }
		for kind in ap.Kind { append(&jobs, Hunt{kind = kind, seed = SEED + 100 + u64(i), dwell = dwell, purse = 160 if r.quick else 800}) }
	}
	in_parallel(jobs[:], proc(j: ^Hunt) {
		keys := ap.episode(j.seed, j.dwell)
		d := desk_make(j.purse, ap.TICKS)
		defer desk_delete(&d)
		ap.scheme(&d, j.kind, {}, keys[:], j.bought[:j.purse + 1])
		rng := q3.Rng{j.seed + 1000}
		for purse, i in PURSES {
			if purse > j.purse { break }
			j.attacks[i].receipt = {seed = j.seed, purse = u32(purse), kind = j.kind, dwell = u8(j.dwell)}
			ap.way_there(&d, purse, j.attacks[i].lies[:])
			for _ in 0 ..< 200 {
				lies: [ap.TICKS]u16
				for left := purse; left > 0; {
					at := q3.below(&rng, ap.TICKS * 16)
					if lies[at >> 4] >> (at & 15) & 1 == 1 { continue }
					lies[at >> 4] |= 1 << (at & 15)
					left -= 1
				}
				s: ap.State
				wrong, _ := ap.suffer(&s, j.kind, keys[:], lies[:])
				j.chance[i] += wrong
			}
		}
	})
	for &j, n in jobs {
		name := fmt.tprintf("%v.dwell%d.%d", j.kind, j.dwell, n / len(ap.Kind))
		bought, luck: [len(PURSES)]i64
		shielded := j.kind >= .SHIELD
		each := 9 if j.kind == .SHIELD else 8
		for purse, i in PURSES {
			if purse > j.purse { break }
			a := &j.attacks[i]
			check(r, 4, ap.seal(a, &r.chain) && a.receipt.wrong == u32(j.bought[purse]), "an attack does not do what the liar claims")
			append(&r.attacks, a^)
			if n < len(ap.Kind) && i < 4 { check(r, 4, j.bought[purse] >= AS_GOOD_AS[j.kind][i], "the liar has got worse") }
			bought[i], luck[i] = i64(j.bought[purse]), i64(j.chance[i])
			if purse >= 80 && purse <= 480 { check(r, 4, bought[i] * 200 > 2 * luck[i] || j.kind == .NEAREST, "placing signs well is not even twice as good as chance") }
			if shielded {
				// A sign is seen for a whole window. For free come the old key after a change, eight mismatches a tick, and the
				// first tick, which also stands for the ones before it.
				again := ap.WINDOW * (ap.WINDOW - 1) / 2
				toll := each * again * ((ap.TICKS / j.dwell - 1) * 8 + ap.weight(a.lies[0]))
				check(r, 4, int(bought[i]) <= each * ap.WINDOW * int(a.receipt.spent) + toll, "the shield broke its promise")
				if j.dwell == 50 && purse >= 80 {
					for other in 0 ..< int(ap.Kind.SHIELD) { check(r, 4, jobs[n / len(ap.Kind) * len(ap.Kind) + other].bought[purse] > j.bought[purse], "another tracker is harder to fool than the shield") }
				}
			}
		}
		last := 4 if r.quick else len(PURSES)
		fact(r, fmt.tprintf("bought.%s", name), ..bought[:last])
		fact(r, fmt.tprintf("chance.%s", name), ..luck[:last])
	}
}

Plain :: struct {
	dwell: int,
	pct:   u32,
	wrong: [ap.Kind]i64,
}

gate_5 :: proc(r: ^Report) {
	jobs: [dynamic]Plain
	defer delete(jobs)
	for dwell in ([3]int{20, 50, 200}) { for i in 0 ..< 10 { append(&jobs, Plain{dwell = dwell, pct = u32(5 * i)}) } }
	in_parallel(jobs[:], proc(j: ^Plain) {
		rng := q3.Rng{SEED + 5000 + u64(j.dwell) * 100 + u64(j.pct)}
		for _ in 0 ..< 100 {
			keys := ap.episode(q3.next(&rng), j.dwell)
			s: [ap.Kind]ap.State
			for key in keys {
				mask := random_mask(&rng, u16(key), j.pct)
				for kind in ap.Kind { j.wrong[kind] += i64(ap.wrong_sides(&s[kind], kind, ap.track(&s[kind], kind, mask), u16(key))) }
			}
		}
	})
	for dwell, d in ([3]int{20, 50, 200}) {
		sum: [ap.Kind]i64
		for &j in jobs[d * 10:][:10] {
			w := j.wrong
			for v, kind in w { sum[kind] += v }
			fact(r, fmt.tprintf("plain.dwell%d.%d", dwell, j.pct), w[.NEAREST], w[.CLIPPED], w[.V2], w[.V2_SIGNED], w[.V3], w[.V3_KNOWN], w[.SHIELD], w[.SHIELD_KNOWN])
		}
		// All sides of all ticks: 10 * 100 * 200 * DIE. One in a hundred of them is a point.
		if dwell >= 50 { check(r, 5, (sum[.SHIELD] - sum[.V3]) * 100 < 10 * 100 * ap.TICKS * ap.DIE, "the shield costs more than one point on ordinary noise") }
		check(r, 5, sum[.SHIELD] < sum[.V2], "V2 is better on ordinary noise than the shield")
	}
}

gate_6 :: proc(r: ^Report) {
	n := min(len(r.attacks), 64)
	attacks := make([]ap.Attack, n)
	defer delete(attacks)
	chain := cold.start()
	for &a, i in attacks {
		a = r.attacks[i]
		check(r, 6, ap.seal(&a, &chain) && a == r.attacks[i], "sealing again gives another receipt")
	}
	image := make([]u8, cold.snapshot_bytes(n))
	defer delete(image)
	check(r, 6, cold.encode(chain, attacks, image), "encode")
	back, fault := cold.decode(image)
	check(r, 6, fault == .NONE && back == chain, "a good snapshot was refused")
	sum := u64(0)
	for x in image { sum = q3.mix(sum, u64(x)) }
	fact(r, "snapshot", i64(len(image)), i64(chain.root), i64(sum))
	poor := attacks[0]
	poor.receipt.purse = poor.receipt.spent - 1
	was := chain
	check(r, 6, !ap.seal(&poor, &chain) && chain == was, "an attack beyond its purse was sealed")
}

// Two made-up attacks for tests of storage.
sample :: proc() -> []u8 {
	attacks: [2]ap.Attack
	chain := cold.start()
	for &a, i in attacks {
		a.receipt = {seed = u64(i), purse = 700, kind = .SHIELD if i == 0 else .V3, dwell = 50}
		keys := ap.episode(u64(i), 50)
		for &lie, t in a.lies { lie = ap.toward(u16(keys[t]), 1 + u16(keys[t]) % 15, 4) if t % 3 == 0 else 0 }
		if !ap.seal(&a, &chain) { os.exit(1) }
	}
	image := make([]u8, cold.snapshot_bytes(len(attacks)))
	if !cold.encode(chain, attacks[:], image) { os.exit(1) }
	return image
}
