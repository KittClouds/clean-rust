package main

import cold "../cold"
import q3 "../src"
import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"

GATES :: 8

GATE_NAMES := [GATES]string {
	"Q3-G0 determinism and memory", "Q3-G1 rivals score as sealed", "Q3-G2 skipping transforms is exact", "Q3-G3 evidence stays in bounds",
	"Q3-G4 parity against QST-V2", "Q3-G5 single targets against QST-V2", "Q3-G6 the streams of nemesis", "Q3-G7 receipts and snapshot",
}

SEED :: u64(0xF3B2_0000) // no constant was chosen on these streams
NOISES :: 10 // 0, 5 .. 45 %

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
	gate_4(&r, 16, 1)
	gate_4(&r, 64, 1)
	gate_4(&r, 256, 4)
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
	if os.write_entire_file(fmt.tprintf("%s/qst_v3_run_raw.json", dir), b.buf[:]) != nil { return 2 }
	fmt.printfln("GATES_FAILED=%d CHECKS=%d FACTS=%d", bad, total, r.count)
	return 0 if bad == 0 else 1
}

@(private = "file")
input_for :: proc(rng: ^q3.Rng, mode: q3.Mode) -> u64 {
	return q3.next(rng) & (15 if mode == .ONE_HOT else 65535) if q3.below(rng, 4) == 0 else (3 if mode == .ONE_HOT else 0xCCCC)
}

gate_0 :: proc(r: ^Report, track: ^mem.Tracking_Allocator) {
	check(r, 0, size_of(q3.Receipt_64) == 64, "receipt layout")
	before := track.total_allocation_count
	roots: [2]u64
	for &root in roots {
		chain: q3.Chain
		for mode in q3.Mode {
			t := q3.Tracker{mode = mode}
			rng := q3.Rng{5}
			for _ in 0 ..< 10_000 { q3.step(&t, &chain, input_for(&rng, mode)) }
		}
		root = chain.root
	}
	check(r, 0, roots[0] == roots[1], "the same input gave another chain")
	check(r, 0, track.total_allocation_count == before, "a hot call allocated")
	need, gain: [65]i64
	for i in 0 ..< 65 { need[i], gain[i] = i64(q3.NEED[i]), i64(q3.GAIN[i]) }
	fact(r, "table.need", ..need[:])
	fact(r, "table.gain", ..gain[:])
	fact(r, "hot_calls", 60_000, i64(track.total_allocation_count - before), i64(roots[0]))
}

Sealed :: struct {
	k, dwell: int,
	hits:     [NOISES]u32,
}

// Hits of QST-V2 in the sealed receipt of qst-a001, for no noise, 5 % .. 45 %.
SEALED_PARITY := [?]Sealed {
	{16, 20, {20000, 19892, 19678, 19371, 18615, 17138, 13763, 7291, 3171, 1766}},
	{16, 50, {20000, 19965, 19897, 19768, 19492, 18783, 17350, 14031, 7137, 2115}},
	{16, 200, {20000, 19999, 19999, 19967, 19879, 19703, 19198, 17962, 12495, 3131}},
	{64, 50, {20000, 20000, 20000, 20000, 19994, 19939, 19634, 18584, 15274, 3398}},
	{256, 50, {20000, 20000, 20000, 20000, 20000, 20000, 20000, 19956, 18784, 9831}},
}
SEALED_ONE_HOT := [?]Sealed {
	{16, 10, {18100, 17859, 17615, 17265, 17025, 16596, 16121, 15610, 14772, 14034}},
	{16, 50, {19700, 19652, 19580, 19452, 19307, 19244, 18945, 18716, 18288, 17717}},
	{16, 200, {20000, 19984, 19942, 19924, 19813, 19631, 19484, 19195, 18798, 18276}},
}

gate_1 :: proc(r: ^Report) {
	OLD :: u64(0xF1A1_0000)
	p := new(q3.Parity_Result)
	h := new(q3.One_Hot_Result)
	defer free(p)
	defer free(h)
	for s in SEALED_PARITY {
		for want, i in s.hits {
			pct := u32(5 * i)
			seed := OLD + u64(s.k) * 1000 + u64(s.dwell) * 100_000 + u64(pct)
			switch s.k {
			case 16:
				q3.parity_tournament(16, 1, seed, pct, pct, s.dwell, false, p)
			case 64:
				q3.parity_tournament(64, 1, seed, pct, pct, s.dwell, false, p)
			case 256:
				q3.parity_tournament(256, 4, seed, pct, pct, s.dwell, false, p)
			}
			check(r, 1, p.v2.hits == want, "V2 on signs does not score as its own package says")
		}
	}
	for s in SEALED_ONE_HOT {
		for want, i in s.hits {
			pct := u32(5 * i)
			q3.one_hot_tournament(OLD + 1 + u64(s.dwell) * 100_000 + u64(pct), pct, pct, s.dwell, h)
			check(r, 1, h.strikes.hits == want, "V2 on single targets does not score as its own package says")
		}
	}
}

// Every one of the 65,536 observations, against every evidence level up to the threshold.
gate_2 :: proc(r: ^Report) {
	differs, worst := 0, min(i32)
	score: [16]i16
	for m in 0 ..< 65536 {
		q3.spectrum(16, 1, [1]u64{u64(m)}, &score)
		for own_key in 0 ..< 16 {
			own := i32(score[own_key])
			for v, i in score {
				if i != own_key { worst = max(worst, abs(i32(v)) - own - (2 * (16 - own) - 16)) }
			}
		}
		for top in 0 ..= i16(40) {
			a := q3.Parity(16, 1){key = 6, seen = 9, code = q3.walsh_code(6, 16, 1), top = top, as_is = top, turned = top, level = 9000}
			a.as_is[6] = 0
			b := a
			ka, _ := q3.parity_step(&a, q3.Sign.EITHER, [1]u64{u64(m)})
			kb, _ := q3.parity_step(&b, q3.Sign.EITHER, [1]u64{u64(m)}, true)
			differs += int(a != b || ka != kb)
		}
	}
	check(r, 2, worst == 0, "the bound does not hold or is never reached")
	check(r, 2, differs == 0, "skipping changed the state")
	fact(r, "skip_exhaustive", 65536 * 41, i64(differs), i64(worst))
}

gate_3 :: proc(r: ^Report) {
	stress :: proc(r: ^Report, $K, $W: int) {
		rng := q3.Rng{u64(K) + 9}
		highest, changes := i16(0), 0
		s: q3.Parity(K, W)
		sign := q3.Sign.EITHER
		for t in 0 ..< 20_000 {
			if t % 500 == 0 { s, sign = {}, q3.Sign(t / 500 % 2) }
			mask: [W]u64
			for &m in mask { m = q3.next(&rng) }
			if t % 3 != 0 { mask = q3.walsh_code(u16(q3.below(&rng, 3)) + 1, K, W) } // clean signs from three keys, jumping about
			if t % 7 == 0 { for &m in mask { m = ~m } }
			when K < 64 { mask[0] &= 1 << uint(K) - 1 }
			was := s.key
			q3.parity_step(&s, sign, mask)
			changes += int(was != s.key)
			top := i16(0)
			low := i16(0)
			for i in 0 ..< K {
				top = max(top, s.as_is[i], s.turned[i])
				low = min(low, s.as_is[i], s.turned[i])
			}
			own := s.turned[s.key] if s.is_turned else s.as_is[s.key]
			check(r, 3, top == s.top && low == 0 && own == 0 && top <= q3.need_at(0xFFFF, K), "evidence out of bounds")
			check(r, 3, sign == .EITHER || (!s.is_turned && s.turned == [K]i16{}), "a known sign was turned")
			code := q3.walsh_code(s.key, K, W)
			if s.is_turned { for &c in code { c = ~c }; when K < 64 { code[0] &= 1 << uint(K) - 1 } }
			check(r, 3, s.code == code && s.level >= 0 && s.level <= 65536, "answer and its signs disagree")
			highest = max(highest, top)
		}
		fact(r, fmt.tprintf("stress.k%d", K), i64(highest), i64(changes))
	}
	stress(r, 16, 1)
	stress(r, 64, 1)
	stress(r, 256, 4)
	rng := q3.Rng{8}
	s: q3.One_Hot
	changes := 0
	for t in 0 ..< 60_000 {
		if t % 1000 == 0 { s = {} }
		was := s.answer
		q3.one_hot_step(&s, u8(q3.below(&rng, 16 if t / 1000 % 2 == 0 else 3)))
		changes += int(was != s.answer)
		fine := s.evidence[s.answer] == 0 && s.level >= 0 && s.level <= 65536
		for e in s.evidence { fine &&= e >= 0 && e <= q3.HIT_NEED }
		check(r, 3, fine, "evidence out of bounds")
	}
	fact(r, "stress.one_hot", i64(changes))
}

// Sum and sum of squares over the paired episodes of all noise levels.
Pair :: struct {
	sum, squares: i64,
	cells_won, cells_lost: i64, // by more than three standard errors
}

pair_add :: proc(p: ^Pair, a, b: ^q3.Track) {
	for v, i in a.each {
		d := i64(v - b.each[i])
		p.sum += d
		p.squares += d * d
	}
	p.cells_won += i64(q3.clearly_better(&a.each, &b.each))
	p.cells_lost += i64(q3.clearly_better(&b.each, &a.each))
}

clear :: proc(p: Pair) -> bool { return p.sum > 0 && p.sum * p.sum > 9 * p.squares }

put_pair :: proc(r: ^Report, name: string, p: Pair) { fact(r, name, p.sum, p.squares, p.cells_won, p.cells_lost) }

DRIFTS := [4][2]u32{{5, 35}, {35, 5}, {10, 45}, {45, 10}}

gate_4 :: proc(r: ^Report, $K, $W: int) {
	t := new(q3.Parity_Result)
	defer free(t)
	for turning in ([2]bool{false, true}) {
		for dwell in ([3]int{20, 50, 200}) {
			plain, known, clipped: Pair
			name := fmt.tprintf("parity.k%d.dwell%d%s", K, dwell, ".turning" if turning else "")
			for i in 0 ..< NOISES {
				pct := u32(5 * i)
				q3.parity_tournament(K, W, SEED + u64(K) * 1000 + u64(dwell) * 100_000 + u64(pct) + (500 if turning else 0), pct, pct, dwell, turning, t)
				check(r, 2, t.eager_differs == 0, "skipping changed the state")
				fact(r, fmt.tprintf("%s.%d", name, pct), i64(t.v3.hits), i64(t.v3.transforms), i64(t.v3_known.hits), i64(t.v2.hits), i64(t.v2.transforms), i64(t.v2_signed.hits), i64(t.clipped.hits))
				pair_add(&plain, &t.v3, &t.v2)
				pair_add(&known, &t.v3_known, &t.v2_signed)
				pair_add(&clipped, &t.v3_known, &t.clipped)
			}
			put_pair(r, fmt.tprintf("%s.v3_against_v2", name), plain)
			check(r, 4, clear(plain), "V3 is not clearly better than V2 over all noise levels")
			if turning { continue } // a rule that takes the sign as known has no chance there
			put_pair(r, fmt.tprintf("%s.known_against_signed_v2", name), known)
			check(r, 4, clear(known), "with a known sign V3 is not clearly better than V2 with the sign kept")
			if K == 16 {
				put_pair(r, fmt.tprintf("%s.known_against_clipped", name), clipped)
				check(r, 4, clear(clipped), "with a known sign V3 is not clearly better than the clipped counter")
			}
		}
	}
	for d, i in DRIFTS {
		q3.parity_tournament(K, W, SEED + 0x4000_0000 + u64(K) * 1000 + u64(i), d[0], d[1], 50, false, t)
		p: Pair
		pair_add(&p, &t.v3, &t.v2)
		fact(r, fmt.tprintf("drift.k%d.%d_to_%d", K, d[0], d[1]), i64(t.v3.hits), i64(t.v2.hits), p.cells_won, p.cells_lost)
		check(r, 4, p.cells_lost == 0, "V3 loses to V2 when the noise changes")
	}
}

gate_5 :: proc(r: ^Report) {
	t := new(q3.One_Hot_Result)
	defer free(t)
	for dwell in ([4]int{10, 20, 50, 200}) {
		strikes, clipped: Pair
		for i in 0 ..< NOISES {
			pct := u32(5 * i)
			q3.one_hot_tournament(SEED + 1 + u64(dwell) * 100_000 + u64(pct), pct, pct, dwell, t)
			fact(r, fmt.tprintf("one_hot.dwell%d.%d", dwell, pct), i64(t.v3.hits), i64(t.strikes.hits), i64(t.clipped.hits), i64(t.last_seen.hits))
			pair_add(&strikes, &t.v3, &t.strikes)
			pair_add(&clipped, &t.v3, &t.clipped)
		}
		put_pair(r, fmt.tprintf("one_hot.dwell%d.v3_against_v2", dwell), strikes)
		put_pair(r, fmt.tprintf("one_hot.dwell%d.v3_against_clipped", dwell), clipped)
		// At 10 ticks a target there is hardly time to weigh anything: reported, not demanded.
		if dwell > 10 {
			check(r, 5, clear(strikes), "V3 is not clearly better than the two strikes")
			check(r, 5, clear(clipped), "V3 is not clearly better than the clipped counter")
		}
	}
	for d, i in DRIFTS {
		q3.one_hot_tournament(SEED + 0x4000_0000 + u64(i), d[0], d[1], 50, t)
		p: Pair
		pair_add(&p, &t.v3, &t.strikes)
		fact(r, fmt.tprintf("drift.one_hot.%d_to_%d", d[0], d[1]), i64(t.v3.hits), i64(t.strikes.hits), p.cells_won, p.cells_lost)
		check(r, 5, p.cells_lost == 0, "V3 loses to V2 when the noise changes")
	}
}

// Sealed in nemesis-a001: the best score that any program of up to four steps reached on the search streams, the score of
// its champion on the final streams, and the target on both.
NEMESIS := [q3.Nemesis_Game]struct {
	search_best, search_target, final_champion, final_target: int,
} {
	.PARITY  = {50786, 51249, 202365, 202955},
	.SIGNED  = {55717, 54538, 222365, 218630},
	.ONE_HOT = {61292, 60968, 245062, 243612},
}

gate_6 :: proc(r: ^Report) {
	for want, game in NEMESIS {
		ours, targets: [2]int
		for part in 0 ..< 2 {
			for i in 0 ..< NOISES {
				a, b := q3.nemesis_streams(game, u64(part * 2), u32(5 * i), 1 if part == 0 else 4)
				ours[part] += a
				targets[part] += b
			}
		}
		check(r, 6, targets == {want.search_target, want.final_target}, "these are not the streams of nemesis")
		check(r, 6, ours[0] > want.search_best, "a program of four steps is at least as good on the search streams")
		check(r, 6, ours[1] > want.final_champion && ours[1] > want.final_target, "the champion or the target is at least as good on the final streams")
		fact(r, fmt.tprintf("nemesis.%v", game), i64(ours[0]), i64(want.search_best), i64(targets[0]), i64(ours[1]), i64(want.final_champion), i64(targets[1]))
	}
}

gate_7 :: proc(r: ^Report) {
	for mode in q3.Mode {
		image := sample(mode, 200)
		defer delete(image)
		t, chain, fault := cold.decode(image)
		root := chain.root
		check(r, 7, fault == .NONE && t.mode == mode && chain.epoch == 200, "a good snapshot was refused")
		// The loaded tracker goes on exactly like one that never stopped.
		whole := q3.Tracker{mode = mode}
		c := cold.start(mode)
		rng := q3.Rng{u64(mode) + 70}
		skipped := 0
		for _ in 0 ..< 200 { skipped += int(q3.step(&whole, &c, input_for(&rng, mode)).status == .SKIPPED) }
		check(r, 7, whole == t && c == chain, "the loaded tracker is another one")
		for _ in 0 ..< 100 {
			x := input_for(&rng, mode)
			check(r, 7, q3.step(&whole, &c, x) == q3.step(&t, &chain, x), "the loaded run goes on differently")
		}
		was := t
		refused := q3.step(&t, &chain, 1 << 40)
		check(r, 7, refused.status == .REFUSED && t == was && refused.root == chain.root, "input out of range")
		sum := u64(0)
		for x in image { sum = q3.mix(sum, u64(x)) }
		fact(r, fmt.tprintf("snapshot.%v", mode), i64(len(image)), i64(root), i64(sum), i64(skipped))
	}
	mixed: q3.Tracker
	c: q3.Chain
	root := q3.step(&mixed, &c, 0xCCCC)
	for bit in 0 ..< uint(448) { // every bit of a receipt but the root itself
		x := root
		words := cast(^[8]u64)&x
		at := bit / 64
		if at == 6 { at = 7 }
		words[at] ~= 1 << (bit % 64)
		check(r, 7, q3.receipt_root(&x, 0) != root.root, "a changed bit left the root alone")
	}
}

// Trackers for tests of storage: `ticks` inputs, a quarter of them random.
sample :: proc(mode: q3.Mode, ticks: int) -> []u8 {
	t := q3.Tracker{mode = mode}
	chain := cold.start(mode)
	rng := q3.Rng{u64(mode) + 70}
	receipts := make([]q3.Receipt_64, ticks)
	defer delete(receipts)
	for &x in receipts { x = q3.step(&t, &chain, input_for(&rng, mode)) }
	image := make([]u8, cold.snapshot_bytes(ticks))
	if !cold.encode(mode, chain, receipts, image) { os.exit(1) }
	return image
}
