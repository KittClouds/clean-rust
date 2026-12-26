package palindromia_cli

import "core:fmt"
import "core:strings"
import "core:sync"
import "core:thread"
import pal "../src"

// ---- 1 and 2: engine parity, reversal, conservation, gate and mirror ----

Audit :: struct { mass_step, mass_even, parity, momentum: int }

Engine_Result :: struct {
	ok:                                      bool,
	scalar_ticks, scalar_mismatches:         int,
	reversal_worlds, reversal_bit_errors:    int,
	audit_ticks:                             int,
	audit:                                   [pal.Rule_Mode]Audit,
	gate_ok, mirror_ok:                      bool,
}

run_engine :: proc(s, w: ^strings.Builder) -> (r: Engine_Result) {
	rng := Rng{0xE1}
	for mode in pal.Rule_Mode {
		for _ in 0 ..< 20 {
			p := world(&rng)
			g := pal.grid_from_planes(p)
			for t in 0 ..< 32 {
				p = pal.evolve_planes(mode, p, u64(t), 1)
				g = pal.scalar_step(mode, g, t & 1, false)
				r.scalar_ticks += 1
				if pal.grid_to_planes(g) != p { r.scalar_mismatches += 1 }
			}
		}
		for _ in 0 ..< 50 {
			start := world(&rng)
			back := pal.reverse_planes(mode, pal.evolve_planes(mode, start, 0, 1000), 1000, 1000)
			r.reversal_worlds += 1
			r.reversal_bit_errors += pal.distance(start, back)
		}
		a := &r.audit[mode]
		r.audit_ticks = 0
		for _ in 0 ..< 50 {
			p := world(&rng)
			previous := p
			for t in u64(0) ..< 200 {
				q := pal.evolve_planes(mode, p, t, 1)
				if pal.popcount(q) != pal.popcount(p) { a.mass_step += 1 }
				if t > 0 && pal.popcount(q) != pal.popcount(previous) { a.mass_even += 1 }
				if pal.even_sublattice_parity(q) != pal.even_sublattice_parity(p) { a.parity += 1 }
				x0, y0 := pal.momentum(p, u8(t & 1))
				x1, y1 := pal.momentum(q, u8((t + 1) & 1))
				if x0 != x1 || y0 != y1 { a.momentum += 1 }
				previous, p = p, q
				r.audit_ticks += 1
			}
		}
	}
	r.gate_ok = true
	for a in ([2]bool{false, true}) { for b in ([2]bool{false, true}) {
		g := pal.bbm_gate(a, b)
		r.gate_ok &&= g == pal.Gate_Result{a && !b, !a && b, a && b, true, true, a || b}
	} }
	r.mirror_ok = pal.bbm_mirror() == pal.Mirror_Result{true, true, true, true, true}

	honoured := true
	for a, mode in r.audit {
		c := pal.RULE_CONTRACT[mode]
		if c & pal.CONTRACT_MASS_STEP != 0 && a.mass_step != 0 { honoured = false }
		if c & (pal.CONTRACT_MASS_STEP | pal.CONTRACT_MASS_EVEN_T) != 0 && a.mass_even != 0 { honoured = false }
		if c & pal.CONTRACT_EVEN_PARITY != 0 && a.parity != 0 { honoured = false }
		if c & pal.CONTRACT_MOMENTUM_XY != 0 && a.momentum != 0 { honoured = false }
	}
	r.ok = r.scalar_mismatches == 0 && r.reversal_bit_errors == 0 && honoured && r.gate_ok && r.mirror_ok &&
		r.audit[.BBM].momentum > 0 && r.audit[.ROT90].momentum > 0

	fmt.sbprintf(s, "  \"scalar_ticks\": %d, \"scalar_mismatches\": %d,\n  \"reversal_worlds\": %d, \"reversal_steps_each_way\": 1000, \"reversal_bit_errors\": %d,\n",
		r.scalar_ticks, r.scalar_mismatches, r.reversal_worlds, r.reversal_bit_errors)
	fmt.sbprintf(s, "  \"audit_ticks_per_rule\": %d,\n  \"violations\": {{", r.audit_ticks)
	for a, mode in r.audit {
		fmt.sbprintf(s, "%s\n    \"%v\": {{\"mass_step\": %d, \"mass_two_steps\": %d, \"even_parity\": %d, \"momentum\": %d}}", "," if mode != .HPP else "", mode, a.mass_step, a.mass_even, a.parity, a.momentum)
	}
	fmt.sbprintf(s, "\n  }},\n  \"gate_ok\": %v, \"mirror_ok\": %v,\n", r.gate_ok, r.mirror_ok)

	// For the verifier: every local table as the packed engine computes it, and four long runs per rule.
	strings.write_string(w, "  \"tables\": {")
	for mode in pal.Rule_Mode {
		fmt.sbprintf(w, "%s\n    \"%v\": [", "," if mode != .HPP else "", mode)
		for inverse in 0 ..< 2 {
			strings.write_string(w, ", [" if inverse == 1 else "[")
			for v in u64(0) ..< 16 {
				p := pal.Planes{v & 1, v >> 1 & 1, v >> 2 & 1, v >> 3}
				q := pal.reverse_planes(mode, p, 1, 1) if inverse == 1 else pal.evolve_planes(mode, p, 0, 1)
				fmt.sbprintf(w, "%s%d", ", " if v > 0 else "", (q[0] & 1) | (q[1] & 1) << 1 | (q[2] & 1) << 2 | (q[3] & 1) << 3)
			}
			strings.write_string(w, "]")
		}
		strings.write_string(w, "]")
	}
	strings.write_string(w, "\n  },\n  \"runs\": [")
	for mode in pal.Rule_Mode { for i in 0 ..< 4 {
		start := world(&rng)
		t0, steps := u64(i & 1), u32(37 + i)
		fmt.sbprintf(w, "%s\n    [\"%v\", %d, %d, ", "," if mode != .HPP || i > 0 else "", mode, t0, steps)
		write_planes(w, start)
		strings.write_string(w, ", ")
		write_planes(w, pal.evolve_planes(mode, start, t0, steps))
		strings.write_string(w, "]")
	} }
	strings.write_string(w, "\n  ],\n")
	return r
}

// ---- 3: every state of a 4x4 torus ----

Period_Result :: struct { ok: bool, longest, cycles: [pal.Rule_Mode]int }

// Two ticks (one even, one odd partition) of a 4x4 torus packed in 16 bits, row by row.
small_two_ticks :: proc(mode: pal.Rule_Mode, state: u16) -> u16 {
	x := state
	for phase in 0 ..< 2 {
		y: u16
		for i := phase; i < 4 + phase; i += 2 { for j := phase; j < 4 + phase; j += 2 {
			at := [4]uint{uint(i & 3) * 4 + uint(j & 3), uint(i & 3) * 4 + uint((j + 1) & 3), uint((i + 1) & 3) * 4 + uint(j & 3), uint((i + 1) & 3) * 4 + uint((j + 1) & 3)}
			b: [4]u8
			for k in 0 ..< 4 { b[k] = u8(x >> at[k] & 1) }
			b = pal.scalar_block(mode, b)
			for k in 0 ..< 4 { y |= u16(b[k]) << at[k] }
		} }
		x = y
	}
	return x
}

run_periods :: proc(s: ^strings.Builder) -> (r: Period_Result) {
	for mode in pal.Rule_Mode {
		seen: [65536]bool
		for start in 0 ..< 65536 {
			if seen[start] { continue }
			n := 0
			for x := u16(start); !seen[x]; x = small_two_ticks(mode, x) { seen[x] = true; n += 1 }
			r.longest[mode] = max(r.longest[mode], n)
			r.cycles[mode] += 1
		}
	}
	r.ok = r.longest[.HPP] == 10 && r.longest[.BBM] == 46 && r.longest[.CRITTERS] == 54 && r.longest[.ROT90] == 106
	strings.write_string(s, "  \"small_torus_longest_period_in_two_tick_units\": {")
	for n, mode in r.longest { fmt.sbprintf(s, "%s\"%v\": %d", ", " if mode != .HPP else "", mode, n) }
	strings.write_string(s, "},\n  \"small_torus_cycles\": {")
	for n, mode in r.cycles { fmt.sbprintf(s, "%s\"%v\": %d", ", " if mode != .HPP else "", mode, n) }
	strings.write_string(s, "},\n")
	return r
}

// ---- 4: exact minimum distance ----

HORIZONS :: 256
CONTROLS :: 64
OTHERS :: [4]pal.Rule_Mode{.HPP, .BBM, .ROT90, .CRITTERS}

Distance_Result :: struct {
	ok:      bool,
	feistel: [HORIZONS + 1]pal.Census, // by horizon; [0] unused
	random:  [CONTROLS]pal.Census,     // codebooks of 12,870 random words
	others:  [4]pal.Census,            // the mass-keeping rules at 16 ticks
	linear:  [pal.Linear_Code][2]int,  // distance, lightest words
}

SPEC_CENSUS :: [5]struct { t: int, c: pal.Census } {
	{4, {1, 56, 363, 4798}}, {8, {12, 2, 2923, 6483}}, {16, {82, 1, 6043, 7045}}, {32, {81, 1, 4627, 10700}}, {64, {84, 1, 1987, 12167}},
}

run_distance :: proc(s: ^strings.Builder) -> (r: Distance_Result) {
	Shared :: struct { r: ^Distance_Result, next: int }
	work :: proc(sh: ^Shared) {
		book := new([pal.ORIGIN_COUNT]pal.Planes)
		defer free(book)
		for {
			job := sync.atomic_add(&sh.next, 1)
			switch {
			case job < HORIZONS:
				pal.build_codebook(book[:], .FEISTEL2X2, u32(job + 1))
				sh.r.feistel[job + 1] = pal.distance_census(book[:])
			case job < HORIZONS + CONTROLS:
				rng := Rng{0xC0DE_0000 + u64(job) << 20}
				for &x in book { x = world(&rng) }
				sh.r.random[job - HORIZONS] = pal.distance_census(book[:])
			case job < HORIZONS + CONTROLS + 4:
				rules := OTHERS
				pal.build_codebook(book[:], rules[job - HORIZONS - CONTROLS], 16)
				sh.r.others[job - HORIZONS - CONTROLS] = pal.distance_census(book[:])
			case:
				return
			}
		}
	}
	shared := Shared{&r, 0}
	threads: [8]^thread.Thread
	for &t in threads { t = thread.create_and_start_with_poly_data(&shared, work) }
	for t in threads { thread.join(t); thread.destroy(t) }
	for code in pal.Linear_Code { r.linear[code][0], r.linear[code][1] = pal.pal_linear_baseline(code) }

	r.ok = r.linear[.RANDOM_SYSTEMATIC] == {96, 1} && r.linear[.EXTENDED_BCH] == {112, 576} && r.others[0].d_min == 2 && r.others[1].d_min == 2
	for want in SPEC_CENSUS { r.ok &&= r.feistel[want.t] == want.c }

	fmt.sbprintf(s, "  \"pairs_per_census\": %d,\n  \"feistel_census\": [", pal.ORIGIN_COUNT * (pal.ORIGIN_COUNT - 1) / 2)
	for c, t in r.feistel { if t > 0 { fmt.sbprintf(s, "%s\n    [%d, %d, %d, %d, %d]", "," if t > 1 else "", t, c.d_min, c.pairs, c.first, c.second) } }
	strings.write_string(s, "\n  ],\n  \"random_codebook_d_min\": [")
	for c, i in r.random { fmt.sbprintf(s, "%s%d", ", " if i > 0 else "", c.d_min) }
	strings.write_string(s, "],\n  \"other_rules_at_16\": {")
	rules := OTHERS
	for c, i in r.others { fmt.sbprintf(s, "%s\"%v\": [%d, %d]", ", " if i > 0 else "", rules[i], c.d_min, c.pairs) }
	fmt.sbprintf(s, "}},\n  \"linear_random\": [%d, %d], \"linear_bch\": [%d, %d],\n", r.linear[.RANDOM_SYSTEMATIC][0], r.linear[.RANDOM_SYSTEMATIC][1], r.linear[.EXTENDED_BCH][0], r.linear[.EXTENDED_BCH][1])
	return r
}

// ---- 5: recovery ----

WEIGHTS :: [10]int{0, 1, 2, 5, 20, 40, 41, 60, 81, 100}
TRIALS :: 1000
WITNESSED :: 100 // the first 100 trials of each weight go to the verifier
BCH_RADIUS :: 55

Score :: struct { right, wrong, tie, outside, nearest_right: int }
Boundary :: struct { k: int, status: pal.Palindromia_Status, index: u32, dist: int }

Recovery_Result :: struct {
	ok:       bool,
	automaton, bch: [10]Score,
	boundary: [5]Boundary,
	undetected: bool, // the origin check accepts the word after all 82 flips
}

flip_random :: proc(rng: ^Rng, y: pal.Planes, k: int) -> pal.Planes {
	flips: pal.Planes
	for pal.popcount(flips) < k { flips |= pal.query_mask(u16(below(rng, 256))) }
	return y ~ flips
}

flip_towards :: proc(from, to: pal.Planes, k: int) -> pal.Planes {
	y, left := from, k
	for i in 0 ..< 256 {
		q := pal.query_mask(u16(i))
		if left > 0 && (from ~ to) & q != {} { y ~= q; left -= 1 }
	}
	return y
}

run_recovery :: proc(s, w: ^strings.Builder) -> (r: Recovery_Result) {
	book := make([]pal.Planes, pal.ORIGIN_COUNT)
	defer delete(book)
	pal.build_codebook(book, .FEISTEL2X2, 16)
	rng := Rng{0x5EC}
	strings.write_string(w, "  \"decode\": [")
	first := true
	witness :: proc(w: ^strings.Builder, first: ^bool, y: pal.Planes, rc: pal.Palindromia_Receipt_64) {
		strings.write_string(w, "\n    [" if first^ else ",\n    [")
		first^ = false
		write_planes(w, y)
		fmt.sbprintf(w, ", \"%v\", %d, %d, %d]", rc.status, i64(rc.origin_index) if rc.origin_index != pal.NO_INDEX else -1, rc.decode_dist, rc.fiber_count)
	}
	r.ok = true
	for k, row in WEIGHTS {
		a, b := &r.automaton[row], &r.bch[row]
		for trial in 0 ..< TRIALS {
			truth := u32(below(&rng, pal.ORIGIN_COUNT))
			y := flip_random(&rng, book[truth], k)
			origin, rc := pal.pal_decode_bounded(y, .FEISTEL2X2, 16, pal.FEISTEL_T16_RADIUS, book)
			#partial switch rc.status {
			case .OK_ORIGIN_VALID, .REPAIRED_WITHIN_RADIUS:
				want, _ := pal.origin_index_to_planes(truth)
				if rc.origin_index == truth && origin == want { a.right += 1 } else { a.wrong += 1 }
			case .REFUSED_AMBIGUOUS_TIE: a.tie += 1
			case:                        a.outside += 1
			}
			n := pal.nearest_in_book(book, y)
			if n.ties == 1 && n.index == truth { a.nearest_right += 1 }
			if trial < WITNESSED { witness(w, &first, y, rc) }

			// The same job for the linear code: same message, same number of flips.
			n = pal.linear_nearest(.EXTENDED_BCH, flip_random(&rng, pal.linear_codeword(.EXTENDED_BCH, truth), k))
			if n.ties == 1 && n.index == truth { b.nearest_right += 1 }
			switch {
			case n.ties > 1:             b.tie += 1
			case n.dist > BCH_RADIUS:    b.outside += 1
			case n.index == truth:       b.right += 1
			case:                        b.wrong += 1
			}
		}
		if k <= 40 && a.right != TRIALS { r.ok = false }
		if k <= BCH_RADIUS && b.right != TRIALS { r.ok = false }
	}
	want := [5]Boundary {
		{0, .OK_ORIGIN_VALID, 6043, 0}, {40, .REPAIRED_WITHIN_RADIUS, 6043, 40}, {41, .REFUSED_AMBIGUOUS_TIE, pal.NO_INDEX, 41},
		{42, .REPAIRED_WITHIN_RADIUS, 7045, 40}, {82, .OK_ORIGIN_VALID, 7045, 0},
	}
	for expected, i in want {
		y := flip_towards(book[6043], book[7045], expected.k)
		_, rc := pal.pal_decode_bounded(y, .FEISTEL2X2, 16, pal.FEISTEL_T16_RADIUS)
		r.boundary[i] = {expected.k, rc.status, rc.origin_index, int(rc.decode_dist)}
		witness(w, &first, y, rc)
		if expected.k == 82 {
			v := pal.pal_verify_origin(y, pal.VAULT_4X4, 8, .FEISTEL2X2, 16)
			r.undetected = v.status == .OK_ORIGIN_VALID && v.origin_index == 7045
		}
	}
	strings.write_string(w, "\n  ],\n")
	r.ok &&= r.boundary == want && r.undetected

	fmt.sbprintf(s, "  \"recovery_trials\": %d,\n  \"recovery\": [", TRIALS)
	for k, i in WEIGHTS {
		a, b := r.automaton[i], r.bch[i]
		fmt.sbprintf(s, "%s\n    {{\"flips\": %d, \"automaton\": {{\"right\": %d, \"wrong\": %d, \"tie\": %d, \"outside\": %d, \"nearest_right\": %d}}, \"bch\": {{\"right\": %d, \"wrong\": %d, \"tie\": %d, \"outside\": %d, \"nearest_right\": %d}}}}",
			"," if i > 0 else "", k, a.right, a.wrong, a.tie, a.outside, a.nearest_right, b.right, b.wrong, b.tie, b.outside, b.nearest_right)
	}
	strings.write_string(s, "\n  ],\n  \"boundary\": [")
	for b, i in r.boundary { fmt.sbprintf(s, "%s[%d, \"%v\", %d, %d]", ", " if i > 0 else "", b.k, b.status, i64(b.index) if b.index != pal.NO_INDEX else -1, b.dist) }
	fmt.sbprintf(s, "],\n  \"origin_check_fooled_at_82\": %v,\n", r.undetected)
	return r
}

// ---- 6: partial observation ----

FIBERS :: 200
ORDERS :: 32

Retro_Result :: struct {
	ok:                                   bool,
	worlds, unsound, bad_queries, largest: int,
	members:                              int, // total size of the 200 fibers
	greedy:                               int, // questions asked, summed over fibers
	random_any, random_useful:            int, // the same, summed over 32 orders per fiber
	greedy_sum, best_sum:                 int, // questions summed over every member of every fiber
}

// Total questions over all members if the greedy rule is followed, and the least any strategy can reach.
greedy_total :: proc(f: []u16) -> int {
	if len(f) <= 1 { return 0 }
	best, bit := len(f) + 1, uint(0)
	for j in uint(0) ..< pal.MAX_ERASED {
		ones := 0
		for x in f { ones += int(x >> j & 1) }
		if worst := max(ones, len(f) - ones); worst < best { best, bit = worst, j }
	}
	yes, no := split(f, bit)
	defer { delete(yes); delete(no) }
	return len(f) + greedy_total(yes) + greedy_total(no)
}

best_total :: proc(f: []u16, memo: ^map[u64]int, all: []u16) -> int {
	if len(f) <= 1 { return 0 }
	key: u64
	for x in f { for y, i in all { if x == y { key |= 1 << uint(i) } } }
	if v, ok := memo[key]; ok { return v }
	least := max(int)
	for j in uint(0) ..< pal.MAX_ERASED {
		yes, no := split(f, j)
		defer { delete(yes); delete(no) }
		if len(yes) > 0 && len(no) > 0 { least = min(least, len(f) + best_total(yes, memo, all) + best_total(no, memo, all)) }
	}
	memo[key] = least
	return least
}

split :: proc(f: []u16, bit: uint) -> (yes, no: []u16) {
	a, b := make([dynamic]u16), make([dynamic]u16)
	for x in f { if x >> bit & 1 == 1 { append(&a, x) } else { append(&b, x) } }
	return a[:], b[:]
}

run_retrodiction :: proc(s, w: ^strings.Builder) -> (r: Retro_Result) {
	rng := Rng{0x3E7}
	strings.write_string(w, "  \"retrodiction\": [")
	for found := 0; found < FIBERS; {
		origin := world(&rng) & world(&rng) & world(&rng) & pal.VAULT_8X8 // each vault cell live one time in eight
		mass := u16(pal.popcount(origin))
		y := pal.evolve_planes(.BBM, origin, 0, 12)
		erased: pal.Planes
		for pal.popcount(erased) < pal.MAX_ERASED { erased |= pal.query_mask(u16(below(&rng, 256))) }
		fiber: [1 << pal.MAX_ERASED]u16
		// What the observer has: the erased cells read as dead.
		got := pal.pal_retrodict(y & ~erased, erased, pal.VAULT_8X8, mass, .BBM, 12, fiber[:])
		r.worlds += 1
		n := int(got.receipt.fiber_count)
		truth, present := u16(0), false
		for j in 0 ..< got.erased { if y & pal.query_mask(got.positions[j]) != {} { truth |= 1 << uint(j) } }
		for x in fiber[:n] { present ||= x == truth }
		if !present { r.unsound += 1 }
		if n < 2 {
			if got.origin != origin { r.unsound += 1 }
			continue
		}
		members := fiber[:n]
		r.members += n
		r.largest = max(r.largest, n)

		fmt.sbprintf(w, "%s\n    [", "," if found > 0 else "")
		write_planes(w, y & ~erased)
		strings.write_string(w, ", ")
		write_planes(w, erased)
		fmt.sbprintf(w, ", %d, ", mass)
		write_planes(w, origin)
		strings.write_string(w, ", [")
		for x, i in members { if i > 0 { strings.write_string(w, ", ") }; write_planes(w, pal.reverse_planes(.BBM, pal.complete(y & ~erased, &got.positions, got.erased, u32(x)), 12, 12)) }
		strings.write_string(w, "], [")

		// Greedy, through the library: ask, fill in the answer, retrodict again.
		seen, open, now := y & ~erased, erased, got
		asked := 0
		for now.receipt.status == .REFUSED_FIBER_OPEN {
			q := pal.query_mask(now.receipt.best_query_bit)
			if open & q == {} { r.bad_queries += 1; break }
			fmt.sbprintf(w, "%s%d", ", " if asked > 0 else "", now.receipt.best_query_bit)
			seen |= y & q
			open &= ~q
			asked += 1
			now = pal.pal_retrodict(seen, open, pal.VAULT_8X8, mass, .BBM, 12)
		}
		strings.write_string(w, "]]")
		if now.receipt.status != .OK_REVERSED || now.origin != origin { r.unsound += 1 }
		r.greedy += asked

		// Random order over all erased cells, and over only those that still tell members apart.
		for useful in ([2]bool{false, true}) { for _ in 0 ..< ORDERS {
			left: [dynamic]u16
			defer delete(left)
			append(&left, ..members)
			unasked := u16(1 << pal.MAX_ERASED - 1)
			count := 0
			for len(left) > 1 {
				j := uint(below(&rng, pal.MAX_ERASED))
				if unasked >> j & 1 == 0 { continue }
				ones := 0
				for x in left { ones += int(x >> j & 1) }
				if useful && (ones == 0 || ones == len(left)) { continue }
				unasked &= ~(u16(1) << j)
				count += 1
				for i := len(left) - 1; i >= 0; i -= 1 { if (left[i] ~ truth) >> j & 1 == 1 { unordered_remove(&left, i) } }
			}
			if left[0] != truth { r.unsound += 1 }
			if useful { r.random_useful += count } else { r.random_any += count }
		} }

		memo := make(map[u64]int)
		r.greedy_sum += greedy_total(members)
		r.best_sum += best_total(members, &memo, members)
		delete(memo)
		found += 1
	}
	strings.write_string(w, "\n  ],\n")
	r.ok = r.unsound == 0 && r.bad_queries == 0 && r.greedy * ORDERS < r.random_any
	fmt.sbprintf(s, "  \"retrodiction\": {{\"worlds\": %d, \"ambiguous_fibers\": %d, \"members\": %d, \"largest_fiber\": %d, \"unsound\": %d, \"bad_queries\": %d, \"greedy_queries\": %d, \"random_orders\": %d, \"random_any_queries\": %d, \"random_useful_queries\": %d, \"greedy_total_over_members\": %d, \"best_possible_total\": %d}},\n",
		r.worlds, FIBERS, r.members, r.largest, r.unsound, r.bad_queries, r.greedy, ORDERS, r.random_any, r.random_useful, r.greedy_sum, r.best_sum)
	return r
}
