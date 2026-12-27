// The pass marks of GATES.md. Every count goes into the result file under a name; the worlds behind it can be replayed from
// their seeds, which the checker does for some of them.
package main

import ar "../src"
import "../cold"
import "../rules"
import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"
import "core:sync"
import "core:thread"

WORKERS :: 6
SEED :: u32(#config(SEED, 0x4152_0100)) // the pilots used others

Report :: struct {
	b:       strings.Builder,
	failed:  int,
	checks:  int,
	records: [cold.MAX_RECORDS]cold.Receipt,
	n:       int,
	root:    u64,
}

put :: proc(r: ^Report, name: string, v: int) {fmt.sbprintf(&r.b, ",\n  \"%s\": %d", name, v)}
check :: proc(r: ^Report, ok: bool, what: string) {
	r.checks += 1
	if !ok {
		r.failed += 1
		if r.failed <= 20 {fmt.printfln("  FAILED %s", what)}
	}
}
gate :: proc(r: ^Report, name: string, was: int, text: string) {
	fmt.printfln("%s %s  %s", name, "PASS" if r.failed == was else "FAIL", text)
}
seal :: proc(r: ^Report, q: cold.Receipt) {
	q := q
	q.magic, q.epoch = cold.RECEIPT_MAGIC, u32(r.n + 1)
	q.root = cold.chain_root(r.root, &q)
	r.root = q.root
	r.records[r.n] = q
	r.n += 1
}

Healer :: enum u8 {
	HEALER,
	TIED, // the same rule, but nobody can write to a neighbour
	HASTY, // no patience
	ASLEEP, // the tiles work only at the end
}
Enemy :: enum u8 {BLANK, JUNK, MAD, CANCER}

Trial :: struct {
	gate:      int,
	healer:    Healer,
	enemy:     Enemy,
	d:         int,
	start:     int, // of a million: flips there from the beginning
	rates:     ar.Rates,
	moments:   int,
	shots:     int,
	slow:      bool,
	lost, restless, sick, struck, carried: int,
	digest:    u32,
	ends:      [8]u8, // of the first shots
	digests:   [8]u32,
}

Bodies :: struct {
	healer, hasty: ar.Body,
	enemy:         [Enemy]ar.Body,
}
load :: proc() -> (b: Bodies) {
	b.healer, _ = rules.assemble(rules.HEALER)
	b.hasty, _ = rules.assemble(rules.HASTY)
	b.enemy[.MAD], _ = rules.assemble(rules.MAD)
	b.enemy[.CANCER], _ = rules.assemble(rules.CANCER)
	return
}

name_of :: proc(t: ^Trial) -> string {
	return fmt.tprintf("g%d.%v.%v.d%d.s%d.r%d-%d-%d-%d.T%d%s", t.gate, t.healer, t.enemy, t.d, t.start, t.rates.cell, t.rates.look, t.rates.tile, t.rates.wire, t.moments, ".slow" if t.slow else "")
}
// Fast and slow runs of the same trial get the same seed.
seed_of :: proc "contextless" (t: ^Trial, shot: int) -> u32 {
	h := ar.scramble(SEED + u32(t.gate))
	for v in ([9]int{int(t.healer), int(t.enemy), t.d, t.start, int(t.rates.cell), int(t.rates.look), int(t.rates.tile), int(t.rates.wire), shot}) {h = ar.scramble(h ~ u32(v))}
	return h
}

prepare :: proc "contextless" (w: ^ar.World, b: ^Bodies, t: ^Trial, shot: int) {
	ar.create(w, t.d, &b.hasty if t.healer == .HASTY else &b.healer, seed_of(t, shot))
	w.fast = !t.slow && t.healer != .HASTY
	w.tied = t.healer == .TIED
	w.enemy, w.junk = b.enemy[t.enemy], t.enemy == .JUNK
	w.rates = t.rates
	if t.start > 0 {
		for &c in w.cells[ar.Kind.FLIP][:t.d * t.d] {c = ar.chance(&w.dice, u32(t.start))}
	}
}

Work :: struct {
	b:       ^Bodies,
	trials:  []Trial,
	next:    int, // shots of all trials, one after the other
	guard:   sync.Mutex,
}
run_trials :: proc(b: ^Bodies, trials: []Trial) {
	work := Work{b = b, trials = trials}
	threads: [WORKERS]^thread.Thread
	for &th in threads {
		th = thread.create_and_start_with_poly_data(&work, proc(work: ^Work) {
			w := new(ar.World)
			defer free(w)
			for {
				n := sync.atomic_add(&work.next, 1)
				at := 0
				for at < len(work.trials) && n >= work.trials[at].shots {
					n -= work.trials[at].shots
					at += 1
				}
				if at == len(work.trials) {return}
				t := &work.trials[at]
				prepare(w, work.b, t, n)
				if t.healer == .ASLEEP {
					for _ in 0 ..< t.moments * w.n {ar.hurt(w)}
				} else {
					for _ in 0 ..< t.moments {ar.moment(w)}
				}
				sick, digest := ar.broken(w), ar.digest(w)
				struck, carried := w.struck, w.carried
				end := ar.finish(w)
				sync.guard(&work.guard)
				t.lost += int(end == .LOST)
				t.restless += int(end == .RESTLESS)
				t.sick += sick
				t.struck += struck
				t.carried += carried
				t.digest ~= ar.scramble(digest ~ u32(n) << 2 ~ u32(end))
				if n < 8 {t.ends[n], t.digests[n] = u8(end), digest}
			}
		})
	}
	for th in threads {
		thread.join(th)
		thread.destroy(th)
	}
}
report :: proc(r: ^Report, trials: []Trial) {
	for &t in trials {
		at := name_of(&t)
		fmt.sbprintf(&r.b, ",\n  \"%s\": [%d, %d, %d, %d, %d, %d, %d", at, t.shots, t.lost, t.restless, t.sick, t.struck, t.carried, t.digest)
		for k in 0 ..< min(t.shots, 8) {fmt.sbprintf(&r.b, ", %d, %d", t.ends[k], t.digests[k])}
		fmt.sbprint(&r.b, "]")
		seal(r, {gate = u8(t.gate), healer = u8(t.healer), enemy = u8(t.enemy), d = u8(t.d), moments = u32(t.moments), shots = u32(t.shots), rates = {t.rates.cell + u32(t.start), t.rates.look, t.rates.tile, t.rates.wire}, lost = u32(t.lost), restless = u32(t.restless), sick = u32(t.sick), digest = t.digest})
	}
}
bad :: proc(t: Trial) -> int {return t.lost + t.restless}
tenths :: proc(part, whole: int) -> string {
	v := (part * 2000 + whole) / (2 * whole)
	return fmt.tprintf("%d.%d", v / 10, v % 10)
}

run_g0 :: proc(r: ^Report, b: ^Bodies, track: ^mem.Tracking_Allocator) {
	was := r.failed
	w := new(ar.World)
	defer free(w)
	t := Trial{d = 13, rates = {1000, 1000, 1000, 1000}, enemy = .CANCER}
	prepare(w, b, &t, 0)
	before := track.total_allocation_count
	for _ in 0 ..< 1000 {ar.moment(w)}
	used := track.total_allocation_count - before
	check(r, used == 0, "heap use")
	_, size := rules.assemble(rules.HEALER)
	put(r, "g0.allocations", int(used))
	put(r, "seed", int(SEED))
	put(r, "g0.instructions", size)
	put(r, "g0.bytes", size_of(ar.Body))
	fmt.sbprint(&r.b, ",\n  \"healer\": [")
	for v, k in b.healer {fmt.sbprintf(&r.b, "%s%d", ", " if k > 0 else "", v)}
	fmt.sbprint(&r.b, "]")
	seal(r, {gate = 0, d = 13, moments = 1000, shots = 1, rates = {1000, 1000, 1000, 1000}, digest = ar.digest(w)})
	gate(r, "AR-G0", was, fmt.tprintf("allocations in 1,000 warm moments: %d; the rule is %d instructions, a tile %d bytes", used, size, size_of(ar.Body)))
}

run_g1 :: proc(r: ^Report, b: ^Bodies) {
	was := r.failed
	list: [2 * 12]Trial
	n := 0
	for enemy in Enemy {
		for d in ([3]int{5, 9, 13}) {
			t := Trial{gate = 1, enemy = enemy, d = d, rates = {3000, 3000, 3000, 3000}, moments = 40, shots = 8}
			list[n], list[n + 12] = t, t
			list[n + 12].slow = true
			n += 1
		}
	}
	run_trials(b, list[:])
	carried, all := 0, 0
	for t, i in list[:12] {
		s := list[i + 12]
		check(r, t.digest == s.digest && t.digests == s.digests && t.lost == s.lost && t.carried < s.carried, "the shortcut changes the outcome")
		carried += t.carried
		all += s.carried
	}
	report(r, list[:])
	gate(r, "AR-G1", was, fmt.tprintf("%d wakings by instructions, or %d of them and a shortcut for the rest: the same worlds, bit for bit", all, carried))
}

// Small damage and single broken tiles, every one there is.
run_g2 :: proc(r: ^Report, b: ^Bodies) {
	was := r.failed
	D :: 7
	w := new(ar.World)
	defer free(w)
	t := Trial{gate = 2, d = D}
	ones, pairs, pairs_lost, longest, shot := 0, 0, 0, 0, 0
	digest: u32
	for kind in ar.Kind {
		for one in 0 ..< D * D {
			for two in one ..< D * D {
				shot += 1
				prepare(w, b, &t, shot)
				for _ in 0 ..< 20 {ar.moment(w)}
				w.cells[kind][one] = true
				w.cells[kind][two] = true
				end := ar.finish(w)
				digest = ar.scramble(digest ~ u32(end) ~ u32(w.moments) << 2)
				longest = max(longest, w.moments)
				if one == two {
					ones += 1
					check(r, end == .KEPT, "one damaged cell")
				} else {
					pairs += 1
					pairs_lost += int(end != .KEPT)
				}
			}
		}
	}
	check(r, pairs_lost * 20 <= pairs, "more than one pair of twenty is lost")
	strikes, slowest := 0, 0
	for enemy in Enemy {
		t.enemy = enemy
		prepare(w, b, &t, 0)
		n := w.n
		for at in 0 ..< n {
			for again in 0 ..< 5 {
				shot += 1
				prepare(w, b, &t, shot)
				where_ := w.order[at]
				ar.strike(w, int(where_ >> 8) * ar.SPAN + int(where_ & 255))
				for w.moments < 200 && ar.broken(w) > 0 {ar.moment(w)}
				slowest = max(slowest, w.moments)
				end := ar.finish(w)
				digest = ar.scramble(digest ~ u32(end) ~ u32(w.moments) << 2)
				check(r, ar.broken(w) == 0 && end != .RESTLESS, "one broken tile")
				check(r, end == .KEPT || enemy == .MAD || enemy == .CANCER, "one broken tile harms")
				strikes += 1
				_ = again
			}
		}
	}
	put(r, "g2.ones", ones)
	put(r, "g2.pairs", pairs)
	put(r, "g2.pairs_lost", pairs_lost)
	put(r, "g2.strikes", strikes)
	put(r, "g2.slowest_mending", slowest)
	seal(r, {gate = 2, d = D, shots = u32(shot), lost = u32(pairs_lost), digest = digest})
	gate(r, "AR-G2", was, fmt.tprintf("%d single damaged cells healed; of %d pairs %d lost; %d broken tiles rewritten by their neighbours, each within %d moments", ones, pairs, pairs_lost, strikes, slowest))
}

SIZES :: [4]int{5, 9, 13, 17}

run_g3 :: proc(r: ^Report, b: ^Bodies) {
	was := r.failed
	list: [6 * 4]Trial
	RATES := [6]int{20_000, 30_000, 40_000, 60_000, 80_000, 100_000}
	n := 0
	for rate in RATES {
		for d in SIZES {
			list[n] = {gate = 3, d = d, start = rate, shots = 10_000}
			n += 1
		}
	}
	run_trials(b, list[:])
	report(r, list[:])
	check(r, bad(list[1 * 4 + 3]) < bad(list[1 * 4 + 1]) && bad(list[1 * 4 + 1]) < bad(list[1 * 4 + 0]), "bigger is better at 3 %")
	check(r, bad(list[5 * 4 + 3]) > bad(list[5 * 4 + 1]) && bad(list[5 * 4 + 1]) > bad(list[5 * 4 + 0]), "bigger is worse at 10 %")
	gate(r, "AR-G3", was, "flips once, then peace; lost of 10,000 for d = 5, 9, 13, 17")
	for rate, i in RATES {
		fmt.printf("  %2d %%:", rate / 10_000)
		for t in list[4 * i:][:4] {fmt.printf(" %5d", bad(t))}
		fmt.println()
	}
}

ALL :: ar.Rates{300, 300, 300, 300}

run_g4 :: proc(r: ^Report, b: ^Bodies) {
	was := r.failed
	SHOTS := [4]int{300, 300, 200, 200}
	list: [4 * 4]Trial
	n := 0
	for enemy in Enemy {
		for d, i in SIZES {
			list[n] = {gate = 4, enemy = enemy, d = d, rates = ALL, moments = 3000, shots = SHOTS[i]}
			n += 1
		}
	}
	run_trials(b, list[:])
	report(r, list[:])
	total: [4]int
	for enemy in Enemy {
		x := list[4 * int(enemy):][:4]
		for t, i in x {
			total[i] += bad(t)
			check(r, t.sick * 100 < t.shots * (t.d * t.d - 1), "one tile of a hundred is broken at the end")
		}
		check(r, bad(x[1]) < bad(x[0]), "9 better than 5")
		if enemy == .MAD || enemy == .CANCER {check(r, (bad(x[2]) + bad(x[3])) * 300 < bad(x[1]) * 400, "13 and 17 better than 9")}
	}
	for i in 1 ..< 4 {check(r, total[i] * SHOTS[i - 1] < total[i - 1] * SHOTS[i], "each step in size helps, all enemies together")}
	gate(r, "AR-G4", was, "everything breaks at 0.03 % for 3,000 moments; lost for d = 5, 9, 13, 17, in %")
	for enemy in Enemy {
		fmt.printf("  %-6v", enemy)
		for t in list[4 * int(enemy):][:4] {fmt.printf(" %5s", tenths(bad(t), t.shots))}
		fmt.println()
	}
}

run_g5 :: proc(r: ^Report, b: ^Bodies, short: bool) {
	was := r.failed
	list := [4]Trial {
		{gate = 5, healer = .ASLEEP, d = 9, rates = ALL, moments = 3000, shots = 200},
		{gate = 5, healer = .TIED, d = 9, rates = ALL, moments = 3000, shots = 32},
		{gate = 5, healer = .HASTY, d = 9, rates = ALL, moments = 3000, shots = 32},
		{gate = 5, d = 9, rates = {300, 300, 0, 300}, moments = 3000, shots = 300}, // rules never break
	}
	if short {
		list[0].shots = 8
		run_trials(b, list[:1])
		report(r, list[:1])
		return
	}
	run_trials(b, list[:])
	report(r, list[:])
	for t in list[:3] {check(r, bad(t) * 3 >= t.shots, "a control loses at least a third")}
	check(r, list[1].sick * 10 >= list[1].shots * 80 * 9, "without mending nine rules of ten are gone")
	check(r, bad(list[3]) * 10 <= list[3].shots, "with rules that never break at most a tenth is lost")
	gate(r, "AR-G5", was, fmt.tprintf("the same at d = 9 without a part of it, lost in %%: work only at the end %s, nobody mends a neighbour %s, no patience %s; and if rules never broke %s", tenths(bad(list[0]), list[0].shots), tenths(bad(list[1]), list[1].shots), tenths(bad(list[2]), list[2].shots), tenths(bad(list[3]), list[3].shots)))
}

run_g6 :: proc(r: ^Report, b: ^Bodies) {
	was := r.failed
	list: [3 * 3]Trial
	n := 0
	for rate in ([3]u32{1000, 2000, 3000}) {
		for d in ([3]int{9, 13, 17}) {
			list[n] = {gate = 6, d = d, rates = {rate, rate, rate, rate}, moments = 300, shots = 1000}
			n += 1
		}
	}
	run_trials(b, list[:])
	report(r, list[:])
	check(r, bad(list[2]) * 2 < bad(list[0]), "at 0.1 % the largest sheet loses less than half as often as the small one")
	check(r, bad(list[8]) * 3 > bad(list[6]) * 2, "at 0.3 % size hardly helps")
	gate(r, "AR-G6", was, "where size stops helping: 300 moments, lost for d = 9, 13, 17, in %")
	for i in 0 ..< 3 {
		fmt.printf("  0.%d %%:", list[3 * i].rates.cell / 1000)
		for t in list[3 * i:][:3] {fmt.printf(" %5s", tenths(bad(t), t.shots))}
		fmt.println()
	}
}

run_g7 :: proc(r: ^Report, b: ^Bodies) {
	was := r.failed
	list: [4 * 3]Trial
	RATES := [3]u32{10_000, 50_000, 100_000}
	n := 0
	for enemy in Enemy {
		for rate in RATES {
			list[n] = {gate = 7, enemy = enemy, d = 13, rates = {0, 0, rate, 0}, moments = 200, shots = 24}
			n += 1
		}
	}
	run_trials(b, list[:])
	report(r, list[:])
	for t in list {
		if t.rates.tile <= 50_000 || t.enemy != .CANCER {check(r, t.sick * 10 < t.shots * 168, "a tenth of the rules is broken")}
	}
	// A square of blank tiles in the middle, the largest that comes back; and one good tile alone among blank ones.
	w := new(ar.World)
	defer free(w)
	t := Trial{gate = 7, d = 13}
	digest: u32
	back: [14]int
	for k in 1 ..= 13 {
		for shot in 0 ..< 10 {
			prepare(w, b, &t, 100 * k + shot)
			low := (14 - k) >> 1
			for at in w.order[:w.n] {
				i, j := int(at >> 8), int(at & 255)
				if i >= low && i < low + k && j >= low && j < low + k {ar.strike(w, i * ar.SPAN + j)}
			}
			for _ in 0 ..< 200 {ar.moment(w)}
			back[k] += int(ar.broken(w) == 0)
			digest = ar.scramble(digest ~ ar.digest(w))
		}
		put(r, fmt.tprintf("g7.square%d", k), back[k])
	}
	largest := 0
	for largest < 13 && back[largest + 1] == 10 {largest += 1}
	check(r, largest >= 8, "a wiped square of 8 by 8 comes back")
	given_up := 0
	for shot in 0 ..< 10 {
		prepare(w, b, &t, 9000 + shot)
		for at in w.order[:w.n] {
			if at != 6 << 8 | 6 {ar.strike(w, int(at >> 8) * ar.SPAN + int(at & 255))}
		}
		for _ in 0 ..< 200 {ar.moment(w)}
		given_up += int(ar.broken(w) == w.n)
		digest = ar.scramble(digest ~ ar.digest(w))
	}
	put(r, "g7.alone_gives_up", given_up)
	seal(r, {gate = 8, d = 13, moments = 200, shots = 140, lost = u32(given_up), digest = digest})
	gate(r, "AR-G7", was, fmt.tprintf("only rules break, at 1, 5 and 10 %% of all wakings; broken at the end, in %%. A wiped square of %d by %d always comes back; a last good tile gives up in %d of 10", largest, largest, given_up))
	for enemy in Enemy {
		fmt.printf("  %-6v", enemy)
		for q in list[3 * int(enemy):][:3] {fmt.printf(" %5s", tenths(q.sick, q.shots * 168))}
		fmt.println()
	}
}

// For the page: whole worlds from given seeds, which its own rule must repeat bit for bit.
write_page_table :: proc(r: ^Report, b: ^Bodies) {
	w := new(ar.World)
	defer free(w)
	for enemy in Enemy {
		fmt.sbprintf(&r.b, ",\n  \"page.%v\": [", enemy)
		for shot in 0 ..< 12 {
			t := Trial{gate = 9, enemy = enemy, d = 5 + 4 * (shot % 3), start = 20_000, rates = {3000, 3000, 3000, 3000}, slow = true}
			prepare(w, b, &t, shot)
			fmt.sbprintf(&r.b, "%s%d, %d", ", " if shot > 0 else "", t.d, seed_of(&t, shot))
			for _ in 0 ..< 3 {
				for _ in 0 ..< 10 {ar.moment(w)}
				fmt.sbprintf(&r.b, ", %d", ar.digest(w))
			}
			end := ar.finish(w)
			fmt.sbprintf(&r.b, ", %d, %d", int(end), ar.digest(w))
		}
		fmt.sbprint(&r.b, "]")
	}
}

// `short` leaves the long trials out; the planted faults are tried with it.
run_gates :: proc(dir: string, track: ^mem.Tracking_Allocator, short := false) -> int {
	r := new(Report)
	defer free(r)
	strings.builder_init(&r.b)
	defer strings.builder_destroy(&r.b)
	r.root = cold.CHAIN_SEED
	b := load()
	run_g0(r, &b, track)
	run_g1(r, &b)
	run_g2(r, &b)
	if short {
		run_g5(r, &b, true)
	} else if r.failed == 0 {
		run_g3(r, &b)
		run_g5(r, &b, false)
		run_g6(r, &b)
		run_g7(r, &b)
	}
	if r.failed == 0 && !short {run_g4(r, &b)}
	write_page_table(r, &b)
	data: [cold.HEAD + cold.MAX_RECORDS * cold.RECORD + cold.DIGEST]u8
	back: [cold.MAX_RECORDS]cold.Receipt
	n := cold.encode(r.records[:r.n], data[:])
	got, fault := cold.decode(data[:n], back[:])
	check(r, n > 0 && got == r.n && fault == .NONE, "G8 sealed file")
	text := fmt.tprintf("{{\n  \"gates_failed\": %d,\n  \"checks\": %d,\n  \"records\": %d,\n  \"chain_head\": \"%016x\"%s\n}}\n", r.failed, r.checks, r.n, r.root, strings.to_string(r.b))
	if os.write_entire_file(fmt.tprintf("%s/ariadne_run_raw.json", dir), transmute([]u8)text) != nil {return 2}
	if os.write_entire_file(fmt.tprintf("%s/%s", dir, SNAPSHOT), data[:n]) != nil {return 2}
	fmt.printfln("CHECKS=%d FAILED=%d RECORDS=%d CHAIN_HEAD=%016x", r.checks, r.failed, r.n, r.root)
	return 0 if r.failed == 0 else 1
}
