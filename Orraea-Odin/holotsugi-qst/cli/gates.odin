package main

import cold "../cold"
import hq "../src"
import "core:fmt"
import "core:math/bits"
import "core:mem"
import "core:os"
import "core:strings"
import "core:thread"

GATES :: 8

GATE_NAMES := [GATES]string {
	"HQ-G0 determinism and memory", "HQ-G1 the law and its family", "HQ-G2 healing with closed eyes", "HQ-G3 lost cells grow back",
	"HQ-G4 records and reading by resemblance", "HQ-G5 following a changing byte", "HQ-G6 noise that changes on the way", "HQ-G7 receipts and snapshot",
}

SEED :: u64(0x4A51_0000_0000) // no rule and no constant was chosen on these streams
DWELLS := [3]int{20, 50, 200}
NOISES :: 10 // 0, 5 .. 45 %
DRIFTS := [4][2]u32{{5, 35}, {35, 5}, {10, 30}, {30, 10}}

Report :: struct {
	checks, failures: [GATES]int,
	first:            [GATES]string,
	facts:            strings.Builder,
	count:            int,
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

run_gates :: proc(dir: string, track: ^mem.Tracking_Allocator) -> int {
	r: Report
	strings.builder_init(&r.facts)
	defer strings.builder_destroy(&r.facts)
	gate_0(&r, track)
	gate_1(&r)
	gate_2(&r)
	gate_3(&r)
	gate_4(&r)
	gate_5(&r)
	gate_6(&r)
	gate_7(&r)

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
	fmt.sbprintf(&b, "\n ],\n \"facts\": {{%s\n }}\n}}\n", strings.to_string(r.facts))
	if os.write_entire_file(fmt.tprintf("%s/holotsugi_qst_run_raw.json", dir), b.buf[:]) != nil { return 2 }
	fmt.printfln("GATES_FAILED=%d CHECKS=%d FACTS=%d", bad, total, r.count)
	return 0 if bad == 0 else 1
}

// A mixed life: mostly noisy sightings of a byte that changes, some rests, losses, additions and bad input.
live :: proc(rng: ^hq.Rng, body: ^hq.Body, chain: ^hq.Chain, byte: ^u8, t: int) -> hq.Receipt_64 {
	if t == 0 { return hq.act(body, chain, .START, u64(hq.word(byte^) ~ hq.noise(rng, 10))) }
	switch hq.below(rng, 16) {
	case 0: return hq.act(body, chain, .REST, 0)
	case 1: return hq.act(body, chain, .REGROW, u64(hq.noise(rng, 75)))
	case 2:
		more := u8(hq.below(rng, 256))
		byte^ ~= more
		return hq.act(body, chain, .ADD, u64(more))
	case 3:
		what := hq.Act(hq.below(rng, 5))
		return hq.act(body, chain, what, 1 << 40 + 7 if what != .REST else 1)
	case 4: byte^ = u8(hq.below(rng, 256))
	}
	return hq.act(body, chain, .SEE, u64(hq.word(byte^) ~ hq.noise(rng, 15)))
}

sample :: proc(n: int) -> []u8 {
	rng := hq.Rng{SEED ~ 0x77}
	body: hq.Body
	chain := cold.start()
	byte := u8(200)
	receipts := make([]hq.Receipt_64, n)
	defer delete(receipts)
	for &r, t in receipts { r = live(&rng, &body, &chain, &byte, t) }
	image := make([]u8, cold.snapshot_bytes(n))
	cold.encode(chain, receipts, image)
	return image
}

gate_0 :: proc(r: ^Report, track: ^mem.Tracking_Allocator) {
	check(r, 0, size_of(hq.Body) == 4, "the body is not 4 bytes")
	check(r, 0, size_of(hq.Receipt_64) == 64, "receipt layout")
	before := track.total_allocation_count
	roots: [2]u64
	seen: [hq.Status]i64
	for &root in roots {
		rng := hq.Rng{SEED ~ 1}
		body: hq.Body
		chain := cold.start()
		byte := u8(9)
		seen = {}
		for t in 0 ..< 20_000 { seen[live(&rng, &body, &chain, &byte, t).status] += 1 }
		root = chain.root
	}
	out: [hq.Player]hq.Score
	hq.tournament(SEED ~ 2, 20, 20, 50, &out)
	check(r, 0, track.total_allocation_count == before, "a step allocated")
	check(r, 0, roots[0] == roots[1], "two equal lives ended differently")
	check(r, 0, seen[.OK] > 0 && seen[.PART] > 0 && seen[.REFUSED] > 0, "not every status was met")
	fact(r, "life_root_high_low", i64(roots[0] >> 32), i64(roots[0] & 0xFFFF_FFFF))
	fact(r, "life_ok_part_refused", seen[.OK], seen[.PART], seen[.REFUSED])
	kept: [hq.Player]i64
	for n, who in hq.KEPT { kept[who] = i64(n) }
	need: [65]i64
	for n, i in hq.NEED { need[i] = i64(n) }
	fact(r, "threshold_by_noise", ..need[:])
	fact(r, "bytes_kept_by_player", ..kept_slice(&kept))
}

@(private = "file")
kept_slice :: proc(k: ^[hq.Player]i64) -> []i64 { return mem.slice_ptr(cast(^i64)k, len(hq.Player)) }

gate_1 :: proc(r: ^Report) {
	weights: [33]i64
	column: [32]u8 // which bits of the byte a cell adds up
	for i in 0 ..< 256 {
		w := hq.word(u8(i))
		weights[bits.count_ones(w)] += 1
		check(r, 1, w & 255 == u32(i), "the first row is not the byte")
		for family in hq.Family { check(r, 1, hq.tally(w, family) == {}, "a legal sheet breaks a law") }
		for j in 0 ..< 256 { if w ~ hq.word(u8(j)) != hq.word(u8(i ~ j)) { check(r, 1, false, "a sum is not legal") } }
	}
	for k in uint(0) ..< 8 {
		check(r, 1, hq.ROW_BITS[k] == hq.word(1 << k), "table of single bits")
		for &c, cell in column { c |= u8(hq.word(1 << k) >> uint(cell) & 1) << k }
	}
	check(r, 1, weights[0] == 1 && weights[12] == 48 && weights[16] == 158 && weights[20] == 48 && weights[32] == 1, "weights")
	laws, of_cell := 0, [32]i64{}
	for a in 0 ..< 32 { for b in a + 1 ..< 32 { for c in b + 1 ..< 32 { for d in c + 1 ..< 32 {
		if column[a] ~ column[b] ~ column[c] ~ column[d] != 0 { continue }
		laws += 1
		for x in ([4]int{a, b, c, d}) { of_cell[x] += 1 }
	} } } }
	for n in of_cell { check(r, 1, n == 35, "a cell with another number of laws") }
	check(r, 1, laws == 280, "laws of four cells")
	// Counted cell by cell, every cell alone must break exactly its own laws; and only legal sheets break none.
	for family in hq.Family {
		for cell in uint(0) ..< 32 { check(r, 1, hq.at(hq.tally(1 << cell, family), cell) == hq.LAWS[family], "a lone cell does not break all its laws") }
	}
	fact(r, "sheets_by_filled_cells", ..weights[:])
	fact(r, "laws_of_four_cells", i64(laws), of_cell[0])
}

// Where all sheets end up at rest. A sheet and the same sheet plus a legal one do the same, so 2^24 sheets with an empty first
// row stand for all 2^32.
Ends :: struct {
	near:                                [16]i64, // by distance to the nearest legal sheet
	home, other, stuck, restless, unclear: [16]i64, // unclear: several legal sheets were nearest and it reached a legal one
	longest:                             i64,
	legal:                               i64,
}
Ends_Job :: struct { from, to: u32, family: hq.Family, e: Ends }

ends_run :: proc(j: ^Ends_Job) {
	for i in j.from ..< j.to {
		start := hq.Body(i << 8)
		byte, d := hq.read(u32(start))
		j.e.near[d] += 1
		w, mark, beats, turn := start, start, i64(0), i64(1)
		settled := false
		for { // until it settles or comes back to a sheet it was in before
			n := hq.rest(w, j.family)
			settled = n == w
			if settled { break }
			w = n
			beats += 1
			if w == mark { break }
			if beats == turn { mark = w; turn *= 2 }
		}
		if settled && hq.tally(u32(w), .NEAR) == {} {
			j.e.legal += int_of(beats == 0)
			if beats > j.e.longest { j.e.longest = beats }
			if byte == hq.NOBODY { j.e.unclear[d] += 1 } else if u32(w) == hq.word(u8(byte)) { j.e.home[d] += 1 } else { j.e.other[d] += 1 }
		} else if settled { j.e.stuck[d] += 1 } else { j.e.restless[d] += 1 }
	}
}

@(private = "file")
int_of :: proc(b: bool) -> i64 { return 1 if b else 0 }

WORKERS :: 8

gate_2 :: proc(r: ^Report) {
	for family in hq.Family {
		jobs: [WORKERS]Ends_Job
		ts: [WORKERS]^thread.Thread
		for &j, i in jobs {
			j = {from = u32(i) << 21, to = u32(i + 1) << 21, family = family}
			ts[i] = thread.create_and_start_with_poly_data(&j, ends_run)
		}
		e: Ends
		for t, i in ts {
			thread.join(t)
			thread.destroy(t)
			p := &jobs[i].e
			for d in 0 ..< 16 {
				e.near[d] += p.near[d]; e.home[d] += p.home[d]; e.other[d] += p.other[d]
				e.stuck[d] += p.stuck[d]; e.restless[d] += p.restless[d]; e.unclear[d] += p.unclear[d]
			}
			e.longest = max(e.longest, p.longest)
			e.legal += p.legal
		}
		all := i64(0)
		for d in 0 ..< 16 { all += e.home[d] + e.other[d] + e.stuck[d] + e.restless[d] + e.unclear[d] }
		check(r, 2, all == 1 << 24, "sheets are missing")
		check(r, 2, e.legal == 1, "an illegal sheet breaks no law, or a legal one moves")
		if family == .KIN { for d in 1 ..= 3 { check(r, 2, e.home[d] == e.near[d], "three wrong cells did not heal") } }
		if family == .NEAR { check(r, 2, e.home[1] == e.near[1], "one wrong cell did not heal") }
		name := "kin" if family == .KIN else "near"
		fact(r, fmt.tprintf("rest_%s_sheets_by_distance", name), ..e.near[:])
		fact(r, fmt.tprintf("rest_%s_home", name), ..e.home[:])
		fact(r, fmt.tprintf("rest_%s_other", name), ..e.other[:])
		fact(r, fmt.tprintf("rest_%s_stuck", name), ..e.stuck[:])
		fact(r, fmt.tprintf("rest_%s_restless", name), ..e.restless[:])
		fact(r, fmt.tprintf("rest_%s_chose_among_several", name), ..e.unclear[:])
		fact(r, fmt.tprintf("rest_%s_longest_way_home", name), e.longest)
	}
}

// The next larger number with as many ones, or 0 when there is none in 32 bits.
next_set :: proc(set: u32) -> u32 {
	low := set & -set
	up := u64(set) + u64(low)
	if up >> 32 != 0 { return 0 }
	return u32(up) | (set ~ u32(up)) >> 2 >> uint(bits.count_trailing_zeros(low))
}

Lost_Job :: struct {
	from:              int,
	grown, tried:      [12]i64,
	wrong:             i64,
}

lost_run :: proc(j: ^Lost_Job) { // every set of up to 11 lost cells that includes cell 0; the sheet looks the same from every cell
	turn := 0
	for n in 1 ..= 11 {
		for rest := u32(1) << uint(n - 1) - 1; ; rest = next_set(rest) {
			if rest >> 31 != 0 { break }
			turn += 1
			if turn % WORKERS == j.from {
				set := rest << 1 | 1
				w := hq.word(u8(set >> 3 ~ set >> 11))
				body, still, _ := hq.regrow(hq.Body(w), set)
				j.tried[n] += 1
				j.grown[n] += int_of(still == 0)
				j.wrong += int_of(u32(body) != w &~ still)
			}
			if rest == 0 || next_set(rest) == 0 { break }
		}
	}
}

gate_3 :: proc(r: ^Report) {
	grown, tried: [12]i64
	jobs: [WORKERS]Lost_Job
	ts: [WORKERS]^thread.Thread
	for &j, i in jobs {
		j.from = i
		ts[i] = thread.create_and_start_with_poly_data(&j, lost_run)
	}
	for t, i in ts {
		thread.join(t)
		thread.destroy(t)
		grown += jobs[i].grown
		tried += jobs[i].tried
		check(r, 3, jobs[i].wrong == 0, "a cell grew back wrong")
	}
	for n in 1 ..= 11 { check(r, 3, grown[n] == tried[n] && tried[n] > 0, "eleven lost cells did not grow back") }
	// One row left, whichever: everything else comes back.
	for row in uint(0) ..< 4 {
		for i in 0 ..< 256 {
			for family in hq.Family {
				body, still, beats := hq.regrow(hq.Body(hq.word(u8(i))), ~(u32(255) << (8 * row)), family)
				check(r, 3, still == 0 && u32(body) == hq.word(u8(i)) && beats <= 3, "one row is not enough")
			}
		}
	}
	fact(r, "regrow_tried_by_lost_cells", ..tried[:])
	fact(r, "regrow_complete_by_lost_cells", ..grown[:])
	rng := hq.Rng{SEED ~ 3}
	share: [25]i64
	for n in 12 ..= 24 { // more cells, 20,000 random sets each
		for _ in 0 ..< 20_000 {
			lost := u32(0)
			for int(bits.count_ones(lost)) < n { lost |= 1 << hq.below(&rng, 32) }
			_, still, _ := hq.regrow(hq.Body(hq.word(77)), lost)
			share[n] += int_of(still == 0)
		}
	}
	fact(r, "regrow_random_sets_of_20000", ..share[:])
}

gate_4 :: proc(r: ^Report) {
	// Any five wrong cells, exhaustively. Reading commutes with adding a legal sheet, which is checked below, so one byte is enough.
	for n in 0 ..= 5 {
		wrong := 0
		for set := u32(1) << uint(n) - 1; ; set = next_set(set) {
			byte, misses := hq.read(hq.word(0xA7) ~ set)
			wrong += int(byte != 0xA7 || misses != n)
			if n == 0 || next_set(set) == 0 { break }
		}
		check(r, 4, wrong == 0, "five wrong cells misread")
	}
	rng := hq.Rng{SEED ~ 4}
	for _ in 0 ..< 200_000 {
		body, sighting, more := hq.Body(hq.next(&rng)), u32(hq.next(&rng)), u8(hq.next(&rng))
		w := hq.word(more)
		for family in hq.Family {
			ok := hq.see(body ~ hq.Body(w), sighting ~ w, family) == hq.see(body, sighting, family) ~ hq.Body(w)
			ok &&= hq.rest(body ~ hq.Body(w), family) == hq.rest(body, family) ~ hq.Body(w)
			check(r, 4, ok, "a record on top disturbs the rule")
		}
		a, n := hq.read(u32(body))
		b, m := hq.read(u32(hq.add(body, more)))
		check(r, 4, n == m && (a == hq.NOBODY && b == hq.NOBODY || a != hq.NOBODY && b == a ~ u16(more)), "a record on top disturbs the reading")
		check(r, 4, hq.add(hq.add(body, more), more) == body, "a record cannot be taken away")
		check(r, 4, a == hq.NOBODY || u16(hq.nearest_low(u32(body))) == a, "two readers disagree")
	}
	// Records arriving on top of each other in a damaged body: 100 records, then all but the last removed again.
	for _ in 0 ..< 1000 {
		bytes: [100]u8
		body := hq.Body(hq.word(0))
		for &b in bytes { b = u8(hq.next(&rng)); body = hq.add(body, b) }
		damage := hq.Body(1 << hq.below(&rng, 32) | 1 << hq.below(&rng, 32) | 1 << hq.below(&rng, 32))
		body ~= damage
		for b in bytes[:99] { body = hq.add(body, b) }
		for _ in 0 ..< 8 { body = hq.rest(body) }
		check(r, 4, u32(body) == hq.word(bytes[99]), "the last of a hundred records was not found")
	}
}

put_scores :: proc(r: ^Report, name: string, out: ^[hq.Player]hq.Score) {
	values: [hq.Player]i64
	for &s, who in out { values[who] = i64(hq.total(&s)) }
	fact(r, name, ..kept_slice(&values))
}

add_scores :: proc(sum: ^[hq.Player]hq.Score, out: ^[hq.Player]hq.Score) { for &s, who in sum { s += out[who] } }

// Out of the sum of the noise levels: who is clearly better than whom. Bit j of entry i: player i beats player j.
put_clear :: proc(r: ^Report, name: string, sum: ^[hq.Player]hq.Score) {
	clear: [hq.Player]i64
	for a in hq.Player { for b in hq.Player { if hq.clearly_better(&sum[a], &sum[b]) { clear[a] |= 1 << uint(b) } } }
	fact(r, name, ..kept_slice(&clear))
}

gate_5 :: proc(r: ^Report) {
	overall: [hq.Player]hq.Score
	for dwell, d in DWELLS {
		sum: [hq.Player]hq.Score
		for l in 0 ..< NOISES {
			pct := u32(5 * l)
			out: [hq.Player]hq.Score
			hq.tournament(SEED | u64(d) << 16 | u64(l) << 8, pct, pct, dwell, &out)
			if l == 0 { check(r, 5, hq.total(&out[.BODY]) == hq.EPISODES * hq.TICKS, "a clean sighting was not followed at once") }
			if pct >= 15 && pct <= 35 { check(r, 5, hq.clearly_better(&out[.BODY], &out[.LATEST]), "not better than the latest sighting at 15 to 35 %") }
			put_scores(r, fmt.tprintf("score_dwell_%d_noise_%d", dwell, pct), &out)
			add_scores(&sum, &out)
		}
		check(r, 5, hq.clearly_better(&sum[.BODY], &sum[.LATEST]), "not better than the latest sighting")
		check(r, 5, hq.clearly_better(&sum[.BODY], &sum[.NEAR]), "the wider family does not help")
		put_clear(r, fmt.tprintf("clear_dwell_%d", dwell), &sum)
		add_scores(&overall, &sum)
	}
	check(r, 5, hq.clearly_better(&overall[.BODY], &overall[.COPIES]), "not better than four copies with a rule of their own")
	put_scores(r, "score_overall", &overall)
	put_clear(r, "clear_overall", &overall)
}

gate_6 :: proc(r: ^Report) {
	overall: [hq.Player]hq.Score
	for dwell, d in DWELLS {
		for drift, l in DRIFTS {
			out: [hq.Player]hq.Score
			hq.tournament(SEED | 1 << 24 | u64(d) << 16 | u64(l) << 8, drift[0], drift[1], dwell, &out)
			check(r, 6, hq.clearly_better(&out[.BODY], &out[.LATEST]), "not better than the latest sighting when the noise changes")
			put_scores(r, fmt.tprintf("score_dwell_%d_noise_%d_then_%d", dwell, drift[0], drift[1]), &out)
			add_scores(&overall, &out)
		}
	}
	put_scores(r, "score_overall_changing_noise", &overall)
	put_clear(r, "clear_overall_changing_noise", &overall)
}

gate_7 :: proc(r: ^Report) {
	STEPS :: 400
	rng := hq.Rng{SEED ~ 7}
	body: hq.Body
	chain := cold.start()
	byte := u8(1)
	receipts := make([]hq.Receipt_64, STEPS)
	defer delete(receipts)
	trace := make([]i64, STEPS * 5)
	defer delete(trace)
	acts: [hq.Act]int
	for &p, t in receipts {
		root, old := chain.root, body
		p = live(&rng, &body, &chain, &byte, t)
		acts[p.act] += 1
		check(r, 7, p.root == hq.receipt_root(&p, root) && p.root == chain.root && p.epoch == u64(t + 1), "root")
		check(r, 7, p.status != .REFUSED || body == old, "a refused input changed the body")
		for i in 0 ..< 8 { // each word with one bit changed; word 6 is the root itself
			if i == 6 { continue }
			q := p
			(^[8]u64)(&q)[i] ~= 1 << hq.below(&rng, 64)
			check(r, 7, hq.receipt_root(&q, root) != p.root, "a word of the receipt is not bound")
		}
		v := trace[5 * t:]
		v[0], v[1], v[2], v[3], v[4] = i64(p.act), i64(p.input), i64(p.body), i64(p.still), i64(p.answer)
	}
	for n in acts { check(r, 7, n > 0, "an act was never tried") }
	fact(r, "trace_act_input_body_still_answer", ..trace)
	fact(r, "trace_root_high_low", i64(chain.root >> 32), i64(chain.root & 0xFFFF_FFFF))

	image := make([]u8, cold.snapshot_bytes(STEPS))
	defer delete(image)
	check(r, 7, cold.encode(chain, receipts, image), "snapshot refused")
	body2, chain2, fault := cold.decode(image)
	check(r, 7, fault == .NONE && body2 == body && chain2 == chain, "snapshot came back different")
	a, b := live(&rng, &body, &chain, &byte, 1), hq.Receipt_64{}
	b = hq.act(&body2, &chain2, a.act, a.input)
	check(r, 7, a == b, "life after loading differs")
}
