package main

import sy "../src"
import st "../stab"
import "core:fmt"
import "core:sync"
import "core:thread"

SAMPLED :: 40 // healings of each trial that the checker sees
WORKERS :: 6

Trial :: struct {
	gate:     int,
	healer:   sy.Healer,
	d:        int,
	rounds:   int,
	whispers: int,
	rate:     int, // of 10,000
	shots:    int,
	seed:     u64,
	failed, unclean, refused, steps: int,
	digest:   u64,
	kept:     []u8,
}

// Runs one shot. Fills fix (and fix2 for X, Y, Z damage) and says whether the stored value was harmed.
shoot :: proc(k: ^Bench, t: ^Trial, shot: int) -> (harmed, clean, ok: bool) {
	seed := sy.shot_seed(t.seed, shot)
	if t.gate == 10 {
		sy.draw_hits(k.p.flips.cells, seed, t.rate, k.mishaps[:], k.phases[:])
		sy.particles(&k.p.flips, k.mishaps[:], k.p.seen_f[:])
		sy.particles(&k.p.phases, k.phases[:], k.p.seen_p[:])
		ok = sy.heal_pair(&k.p, t.healer, t.whispers)
		c1, h1 := sy.judge(&k.p.flips, k.mishaps[:], k.p.fix_f[:])
		c2, h2 := sy.judge(&k.p.phases, k.phases[:], k.p.fix_p[:])
		return h1 || h2, c1 && c2, ok
	}
	lost: []bool
	if t.gate == 7 {
		lost = k.lost[:]
		sy.draw_lost(&k.g, seed, t.rate, k.mishaps[:], lost)
	} else {
		sy.draw_flips(&k.g, seed, t.rate, k.mishaps[:])
	}
	sy.particles(&k.g, k.mishaps[:], k.marks[:])
	ok = sy.heal_one(&k.p, t.healer, &k.g, k.marks[:], lost, k.fix[:])
	clean, harmed = sy.judge(&k.g, k.mishaps[:], k.fix[:])
	return
}

pack :: proc(out: []u8, bits: []bool) {
	for b, i in bits {
		if b {out[i >> 3] |= 1 << uint(i & 7)}
	}
}
kept_bytes :: proc(t: ^Trial) -> int {
	cells := t.d * t.d
	if t.gate == 10 {return 2 * ((cells + 7) >> 3)}
	edges := (cells + (cells - 1) >> 1) * t.rounds if t.rounds > 0 else cells
	return (edges + 7) >> 3
}

run_trial :: proc(k: ^Bench, t: ^Trial) {
	if t.gate == 10 {sy.pair_init(&k.p, t.d)} else {sy.graph_init(&k.g, .FLIP, t.d, t.rounds)}
	bytes := kept_bytes(t)
	word: u64
	for shot in 0 ..< t.shots {
		harmed, clean, ok := shoot(k, t, shot)
		t.failed += int(harmed || !ok)
		t.unclean += int(!clean && ok)
		t.refused += int(!ok)
		if t.healer == .MATCH && t.gate != 10 {t.steps += k.p.m.steps}
		word = word << 1 | u64(harmed)
		if shot & 63 == 63 || shot == t.shots - 1 {
			fold(&t.digest, word)
			word = 0
		}
		if shot < SAMPLED {
			out := t.kept[shot * bytes:][:bytes]
			if t.gate == 10 {
				pack(out[:bytes >> 1], k.p.fix_f[:t.d * t.d])
				pack(out[bytes >> 1:], k.p.fix_p[:t.d * t.d])
			} else {
				pack(out, k.fix[:k.g.n_edges])
			}
		}
	}
}

Work :: struct {
	trials: []Trial,
	next:   int,
	k:      [WORKERS]^Bench,
}

run_trials :: proc(r: ^Report) {
	list := make([dynamic]Trial)
	defer delete(list)
	for by in sy.Healer {
		for d in ([3]int{5, 9, 13}) {
			for rate in ([7]int{400, 600, 800, 900, 1000, 1100, 1200}) {append(&list, Trial{gate = 5, healer = by, d = d, rate = rate, shots = 20_000, seed = 0x5105_0000 + u64(d * 10_000 + rate)})}
			for rate in ([4]int{3000, 4000, 5000, 6000}) {append(&list, Trial{gate = 7, healer = by, d = d, rate = rate, shots = 20_000, seed = 0x5107_0000 + u64(d * 10_000 + rate)})}
		}
		for d in ([3]int{5, 7, 9}) {
			for rate in ([5]int{100, 200, 250, 300, 400}) {append(&list, Trial{gate = 6, healer = by, d = d, rounds = d, rate = rate, shots = 30_000 if rate == 200 else 6000, seed = 0x5106_0000 + u64(d * 10_000 + rate) + (0x10_0000 if rate == 200 else 0)})}
		}
		for d in ([2]int{9, 13}) {
			for rate in ([3]int{1200, 1500, 1800}) {
				for w in ([3]int{0, 1, 3}) {append(&list, Trial{gate = 10, healer = by, d = d, rate = rate, whispers = w, shots = 20_000, seed = 0x5110_0000 + u64(d * 10_000 + rate)})}
			}
		}
	}
	work := new(Work)
	defer free(work)
	work.trials = list[:]
	for &t in list {t.kept = make([]u8, SAMPLED * kept_bytes(&t))}
	defer for &t in list {delete(t.kept)}
	for &k in work.k {k = new(Bench)}
	defer for k in work.k {free(k)}
	threads: [WORKERS]^thread.Thread
	for &th, i in threads {
		th = thread.create_and_start_with_poly_data2(work, i, proc(work: ^Work, i: int) {
			for {
				n := sync.atomic_add(&work.next, 1)
				if n >= len(work.trials) {return}
				run_trial(work.k[i], &work.trials[n])
			}
		})
	}
	for th in threads {
		thread.join(th)
		thread.destroy(th)
	}

	for &t in list {
		at := fmt.tprintf("g%d.%s.d%d.p%d.w%d", t.gate, "union" if t.healer == .UNION else "match", t.d, t.rate, t.whispers)
		put(r, fmt.tprintf("%s.shots", at), t.shots)
		put(r, fmt.tprintf("%s.failed", at), t.failed)
		put(r, fmt.tprintf("%s.steps", at), t.steps)
		check(r, t.unclean == 0 && t.refused == 0, "a repair leaves a particle, or was refused")
		append(&r.shots, ..t.kept)
		if t.whispers != 1 {seal(r, {gate = u8(t.gate), healer = u8(t.healer), d = u8(t.d), extra = u8(t.rounds + t.whispers), rate = u32(t.rate), shots = u32(t.shots), failed = u64(t.failed), unclean = u64(t.unclean), steps = u64(t.steps), digest = t.digest})}
	}
	rate_of :: proc(list: []Trial, gate: int, by: sy.Healer, d, rate, w: int) -> int {
		for t in list {
			if t.gate == gate && t.healer == by && t.d == d && t.rate == rate && t.whispers == w {return t.failed}
		}
		return -1
	}
	table :: proc(r: ^Report, list: []Trial, gate: int, ds, rates: []int, w := 0) {
		for by in sy.Healer {
			for d in ds {
				fmt.printf("  %-5s d=%-2d", "union" if by == .UNION else "match", d)
				if gate == 10 {fmt.printf(" whispers=%d", w)}
				for rate in rates {fmt.printf("  %d.%d%%: %d", rate / 100, rate % 100 / 10, rate_of(list, gate, by, d, rate, w))}
				fmt.println()
			}
		}
	}
	// Below the crossing bigger is better, above it bigger is worse: strictly, for each step in size.
	order :: proc(r: ^Report, list: []Trial, gate: int, ds: []int, low, high: int) {
		for by in sy.Healer {
			for d, i in ds[1:] {
				check(r, rate_of(list, gate, by, d, low, 0) < rate_of(list, gate, by, ds[i], low, 0), "bigger is better below the crossing")
				check(r, rate_of(list, gate, by, d, high, 0) > rate_of(list, gate, by, ds[i], high, 0), "bigger is worse above the crossing")
			}
		}
	}
	was := r.failed
	order(r, list[:], 5, {5, 9, 13}, 800, 1200)
	gate(r, "SY-G5", was, "flips only; failures of 20,000")
	table(r, list[:], 5, {5, 9, 13}, {400, 600, 800, 900, 1000, 1100, 1200})
	was = r.failed
	order(r, list[:], 6, {5, 7, 9}, 200, 400)
	gate(r, "SY-G6", was, "flips and misread checks, d rounds; failures of 6,000, at 2 % of 30,000")
	table(r, list[:], 6, {5, 7, 9}, {100, 200, 250, 300, 400})
	was = r.failed
	order(r, list[:], 7, {5, 9, 13}, 4000, 6000)
	gate(r, "SY-G7", was, "lost cells, first part; failures of 20,000")
	table(r, list[:], 7, {5, 9, 13}, {3000, 4000, 5000, 6000})
	was = r.failed
	for by in sy.Healer {
		for d in ([2]int{9, 13}) {
			for w in ([2]int{1, 3}) {check(r, rate_of(list[:], 10, by, d, 1500, w) < rate_of(list[:], 10, by, d, 1500, 0), "whispering helps")}
		}
	}
	gate(r, "SY-G10", was, "X, Y and Z; failures of 20,000")
	for w in ([3]int{0, 1, 3}) {table(r, list[:], 10, {9, 13}, {1200, 1500, 1800}, w)}
}

// Every lost square of d - 1 by d - 1, whatever the lost cells hold. Smaller ones lie inside these.
run_g7_squares :: proc(r: ^Report, k: ^Bench) {
	was := r.failed
	n := 0
	for kind in sy.Kind {
		for d in ([3]int{5, 7, 9}) {
			sy.graph_init(&k.g, kind, d)
			for corner in 0 ..< 4 {
				for shot in 0 ..< 300 {
					seed := sy.shot_seed(0x5177_0000 + u64(d), shot)
					for r0 in 0 ..< d {
						for c0 in 0 ..< d {
							in_it := r0 >= corner >> 1 && r0 < corner >> 1 + d - 1 && c0 >= corner & 1 && c0 < corner & 1 + d - 1
							k.lost[r0 * d + c0] = in_it
							k.mishaps[r0 * d + c0] = in_it && sy.below(seed, r0 * d + c0, 2) == 1
						}
					}
					sy.particles(&k.g, k.mishaps[:], k.marks[:])
					for by in sy.Healer {
						ok := sy.heal_one(&k.p, by, &k.g, k.marks[:], k.lost[:], k.fix[:])
						clean, harmed := sy.judge(&k.g, k.mishaps[:], k.fix[:])
						check(r, ok && clean && !harmed, "lost square")
						n += 1
					}
				}
			}
		}
	}
	put(r, "g7.squares", n)
	gate(r, "SY-G7", was, fmt.tprintf("lost squares, second part: %d of (d-1) x (d-1), all healed", n))
}

HOP_D :: 13
HOP_SHOTS :: 200
BARE_SHOTS :: 4000

// Whether the hop must succeed, from the hits alone and without the engine. The gates between the sheets copy flips from A
// to B and phases from B to A; what the healers leave over then harms the qubit that arrives on C.
foretell :: proc(k: ^Bench, letter: st.Letter, flips, phases: []bool) -> bool {
	N :: HOP_D * HOP_D
	left_over :: proc(k: ^Bench, g: ^sy.Graph, hits: []bool) -> bool {
		sy.particles(g, hits, k.marks[:])
		sy.heal_union(&k.p.u, g, k.marks[:], nil, k.fix[:])
		_, harmed := sy.judge(g, hits, k.fix[:])
		return harmed
	}
	on_a, on_b: [N]bool
	for q in 0 ..< N {on_a[q], on_b[q] = phases[q] != phases[N + q], flips[q] != flips[N + q]}
	phase := left_over(k, &k.p.phases, on_a[:]) != left_over(k, &k.p.phases, phases[2 * N:])
	flip := left_over(k, &k.p.flips, on_b[:]) != left_over(k, &k.p.flips, flips[2 * N:])
	if letter == .X {return !phase}
	if letter == .Z {return !flip}
	return phase == flip
}

// A stored qubit goes from sheet A to sheet C by way of B, with every cell in danger. Only gates on one or two cells and
// readings of single cells are used for the hop itself; the arriving sheet is healed by its checks.
run_g8 :: proc(r: ^Report, k: ^Bench, s, ready: ^st.State) {
	was := r.failed
	D :: HOP_D
	N :: D * D
	sy.pair_init(&k.p, D)
	flips, phases: [3 * N]bool
	arrived_all, bare_all := 0, 0
	for letter in ([3]st.Letter{.X, .Y, .Z}) {
		for minus in ([2]bool{false, true}) {
			name := fmt.tprintf("g8.%v%s", letter, "minus" if minus else "plus")
			seed := st.mix64(0x5108_0000 + u64(letter) << 1 + u64(minus))
			st.init(ready, 3 * N, seed)
			ok := true
			for at in ([3]int{0, N, 2 * N}) {ok &&= sy.heal_sheet(ready, &k.p, at, .UNION)}
			message, turn := sy.stored(D, 0, letter), sy.stored(D, 0, .X if letter == .Z else .Z)
			sy.steer(ready, &message, &turn, minus)
			xb, xc, zb := sy.stored(D, N, .X), sy.stored(D, 2 * N, .X), sy.stored(D, N, .Z)
			both := xb
			for w in 0 ..< st.HALF {both.x[w] |= xc.x[w]}
			sy.steer(ready, &both, &zb)
			arrived := 0
			for shot in 0 ..< HOP_SHOTS {
				s^ = ready^
				s.seed = sy.shot_seed(seed, shot)
				sy.draw_hits(3 * N, st.mix64(s.seed), 300, flips[:], phases[:])
				hit: st.Pauli
				for q in 0 ..< 3 * N {
					if flips[q] || phases[q] {st.put(&hit, q, .Y if flips[q] && phases[q] else .X if flips[q] else .Z)}
				}
				st.apply(s, &hit)
				for q in 0 ..< N {st.cx(s, q, N + q)}
				read_a, read_b: [N]bool
				for q in 0 ..< N {
					a, b: st.Pauli
					st.put(&a, q, .X)
					st.put(&b, N + q, .Z)
					read_a[q], _ = st.measure(s, &a)
					read_b[q], _ = st.measure(s, &b)
				}
				m1, ok1 := sy.read_stored(&k.p, &k.p.phases, read_a[:], .UNION)
				m2, ok2 := sy.read_stored(&k.p, &k.p.flips, read_b[:], .UNION)
				ok &&= ok1 && ok2 && sy.heal_sheet(s, &k.p, 2 * N, .UNION)
				zc := sy.stored(D, 2 * N, .Z)
				if m1 {st.apply(s, &zc)}
				if m2 {st.apply(s, &xc)}
				there := sy.stored(D, 2 * N, letter)
				came := st.expect(s, &there) == (-1 if minus else 1)
				arrived += int(came)
				check(r, came == foretell(k, letter, flips[:], phases[:]), "the engine and the count of errors disagree")
			}
			check(r, ok, "sheets")

			bare := 0
			for shot in 0 ..< BARE_SHOTS {
				st.init(s, 3, sy.shot_seed(seed, 1_000_000 + shot))
				start, other, there: st.Pauli
				st.put(&start, 0, letter)
				st.put(&other, 0, .X if letter == .Z else .Z)
				sy.steer(s, &start, &other, minus)
				st.h(s, 1)
				st.cx(s, 1, 2)
				sy.draw_hits(3, st.mix64(s.seed), 300, flips[:], phases[:])
				hit: st.Pauli
				for q in 0 ..< 3 {
					if flips[q] || phases[q] {st.put(&hit, q, .Y if flips[q] && phases[q] else .X if flips[q] else .Z)}
				}
				st.apply(s, &hit)
				teleport(s, 0, 1, 2)
				st.put(&there, 2, letter)
				bare += int(st.expect(s, &there) == (-1 if minus else 1))
			}
			check(r, arrived * BARE_SHOTS > bare * HOP_SHOTS, "the sheet arrives more often than the bare qubit")
			put(r, fmt.tprintf("%s.arrived", name), arrived)
			put(r, fmt.tprintf("%s.bare", name), bare)
			arrived_all += arrived
			bare_all += bare
		}
	}
	seal(r, {gate = 8, d = D, rate = 300, shots = 6 * HOP_SHOTS, failed = u64(6 * HOP_SHOTS - arrived_all)})

	// Loops. The product of the checks inside a rectangle touches only cells on its edge, yet it knows whether an odd
	// number of particles is inside. The same number shows when one extra qubit carries a single phase around the loop.
	loops, odd_loops, saving := 0, 0, 0
	digest: u64
	for shot in 0 ..< 60 {
		seed := sy.shot_seed(0x5188_0000, shot)
		ok := st.init(s, N + 1, seed) && sy.heal_sheet(s, &k.p, 0, .UNION)
		check(r, ok, "sheet")
		sy.draw_flips(&k.p.flips, seed, 600, k.mishaps[:])
		sy.particles(&k.p.flips, k.mishaps[:], k.marks[:])
		hit: st.Pauli
		for q in 0 ..< N {
			if k.mishaps[q] {st.put(&hit, q, .X)}
		}
		st.apply(s, &hit)
		for i in 0 ..< 5 {
			top, left := u8(sy.below(seed, 500 + 4 * i, D - 2)), u8(sy.below(seed, 501 + 4 * i, D - 2))
			bottom, right := top + 1 + u8(sy.below(seed, 502 + 4 * i, D - int(top))), left + 1 + u8(sy.below(seed, 503 + 4 * i, D - int(left)))
			loop: st.Pauli
			inside, area := false, 0
			for v in 0 ..< k.p.flips.checks {
				at := k.p.flips.plaquette[v]
				if at.x < top || at.x > bottom || at.y < left || at.y > right {continue}
				one := sy.check_letters(&k.p.flips, v, 0)
				for w in 0 ..< st.HALF {loop.z[w] ~= one.z[w]}
				inside ~= k.marks[v]
				area += 4
			}
			st.h(s, N)
			length := 0
			for q in 0 ..< N {
				if st.has(&loop.z, q) {
					st.cz(s, N, q)
					length += 1
				}
			}
			extra, back: st.Pauli
			st.put(&extra, N, .X)
			st.put(&back, N, .Z)
			want := -1 if inside else 1
			check(r, st.expect(s, &loop) == want && st.expect(s, &extra) == want, "loop")
			if inside {st.apply(s, &back)} // the extra qubit is |+> again
			st.h(s, N)
			loops += 1
			odd_loops += int(inside)
			saving += area - length
			fold(&digest, u64(length) << 1 | u64(inside))
		}
	}
	put(r, "g8.loops", loops)
	put(r, "g8.odd_loops", odd_loops)
	put_u(r, "g8.loop_digest", digest)
	seal(r, {gate = 9, d = D, rate = 600, shots = u32(loops), digest = digest})
	gate(r, "SY-G8", was, fmt.tprintf("stored qubits arrived %d of %d, bare ones %d of %d; %d loops read right, %d of them odd", arrived_all, 6 * HOP_SHOTS, bare_all, 6 * BARE_SHOTS, loops, odd_loops))
}
