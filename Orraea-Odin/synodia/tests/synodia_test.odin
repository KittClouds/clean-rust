package synodia_test

import "../cold"
import "../exact"
import st "../stab"
import sy "../src"
import "core:testing"

Kit :: struct {
	u:                          sy.Union,
	m:                          sy.Match,
	g:                          sy.Graph,
	mishaps, lost, fix:         [sy.MAX_EDGES]bool,
	marks:                      [sy.MAX_NODES]bool,
}

// Every flip pattern of up to k cells, both healers.
all_small :: proc(t: ^testing.T, k: ^Kit, from, left: int) {
	sy.particles(&k.g, k.mishaps[:], k.marks[:])
	sy.heal_union(&k.u, &k.g, k.marks[:], nil, k.fix[:])
	clean, harmed := sy.judge(&k.g, k.mishaps[:], k.fix[:])
	testing.expect(t, clean && !harmed, "union")
	testing.expect(t, sy.heal_match(&k.m, &k.g, k.marks[:], nil, k.fix[:]))
	clean, harmed = sy.judge(&k.g, k.mishaps[:], k.fix[:])
	testing.expect(t, clean && !harmed, "match")
	if left == 0 {return}
	for e in from ..< k.g.n_edges {
		k.mishaps[e] = true
		all_small(t, k, e + 1, left - 1)
		k.mishaps[e] = false
	}
}
@(test)
small_damage_always_heals :: proc(t: ^testing.T) {
	k := new(Kit)
	defer free(k)
	for kind in sy.Kind {
		for d in ([2]int{3, 5}) {
			testing.expect(t, sy.graph_init(&k.g, kind, d))
			all_small(t, k, 0, d >> 1)
		}
	}
	// The same through time, with misread checks.
	testing.expect(t, sy.graph_init(&k.g, .FLIP, 5, 3))
	all_small(t, k, 0, 2)
}

// The matching against every possible repair of a 3 x 3 sheet with two rounds, with and without lost cells.
@(test)
matching_is_lightest :: proc(t: ^testing.T) {
	k := new(Kit)
	defer free(k)
	testing.expect(t, sy.graph_init(&k.g, .PHASE, 3, 1) && k.g.n_edges == 13)
	for lost_bits in ([3]int{0, 0b1_0000_1001_0010, 0b1010_0100_0101}) {
		best: [256]int
		for &b in best {b = 99}
		for bits in 0 ..< 1 << 13 {
			w := 0
			for e in 0 ..< 13 {
				k.mishaps[e] = bits >> uint(e) & 1 == 1
				k.lost[e] = lost_bits >> uint(e) & 1 == 1
				w += int(k.mishaps[e] && !k.lost[e])
			}
			sy.particles(&k.g, k.mishaps[:], k.marks[:])
			at := 0
			for v in 0 ..< 8 {at |= int(k.marks[v]) << uint(v)}
			best[at] = min(best[at], w)
		}
		for want, at in best {
			for v in 0 ..< 8 {k.marks[v] = at >> uint(v) & 1 == 1}
			testing.expect(t, sy.heal_match(&k.m, &k.g, k.marks[:], k.lost[:], k.fix[:]))
			testing.expect_value(t, k.m.steps, want)
		}
	}
}

@(test)
a_known_state :: proc(t: ^testing.T) {
	s := new(st.State)
	defer free(s)
	testing.expect(t, st.init(s, 3, 1) && !st.init(s, 0, 1) && st.init(s, 3, 1))
	st.h(s, 0)
	st.cx(s, 0, 1)
	st.cx(s, 1, 2)
	yyx, xxx, zz: st.Pauli
	for l, q in ([3]st.Letter{.Y, .Y, .X}) {st.put(&yyx, q, l)}
	for q in 0 ..< 3 {st.put(&xxx, q, .X)}
	st.put(&zz, 0, .Z)
	st.put(&zz, 2, .Z)
	testing.expect_value(t, st.expect(s, &xxx), 1)
	testing.expect_value(t, st.expect(s, &yyx), -1)
	testing.expect_value(t, st.expect(s, &zz), 1)
	one: st.Pauli
	st.put(&one, 1, .Z)
	testing.expect_value(t, st.expect(s, &one), 0)
	minus, tossed := st.measure(s, &one)
	again, tossed2 := st.measure(s, &one)
	testing.expect(t, tossed && !tossed2 && again == minus)
	testing.expect_value(t, st.expect(s, &xxx), 0)
}

// Random circuits and measurements of random letters, beside the exact vectors.
@(test)
engine_against_vectors :: proc(t: ^testing.T) {
	s := new(st.State)
	defer free(s)
	for circuit in 0 ..< 200 {
		seed := st.mix64(0x7357_0000 + u64(circuit))
		n := 1 + sy.below(seed, 0, 6)
		v: exact.Vector
		exact.init(&v, n)
		st.init(s, n, seed)
		for i in 1 ..= 50 {
			a, b := sy.below(seed, 3 * i, n), sy.below(seed, 3 * i + 1, n)
			switch sy.below(seed, 3 * i + 2, 6) {
			case 0:
				st.h(s, a)
				exact.h(&v, a)
			case 1:
				st.phase(s, a)
				exact.turn(&v, a, false)
			case 2:
				st.phase_back(s, a)
				exact.turn(&v, a, true)
			case 3:
				if a == b {continue}
				st.cx(s, a, b)
				exact.cx(&v, a, b)
			case 4:
				if a == b {continue}
				st.cz(s, a, b)
				exact.cz(&v, a, b)
			case 5:
				p: st.Pauli
				for q in 0 ..< n {st.put(&p, q, st.Letter(sy.below(seed, 1000 + 8 * i + q, 4)))}
				p.minus = sy.below(seed, 1007 + 8 * i, 2) == 1
				value, length := exact.expect(&v, &p)
				testing.expect_value(t, i64(st.expect(s, &p)) * length, value)
				if i & 1 == 0 {
					st.apply(s, &p)
					v = exact.apply(&v, &p)
				} else {
					minus, _ := st.measure(s, &p)
					exact.project(&v, &p, minus)
				}
			}
		}
		for k in 0 ..< n {
			p := st.stabilizer(s, k)
			value, length := exact.expect(&v, &p)
			testing.expect(t, value == length && length > 0)
		}
	}
}

// More than 64 rows, where words meet: GHZ and pair states whose readings are known.
@(test)
across_the_words :: proc(t: ^testing.T) {
	s := new(st.State)
	defer free(s)
	N :: 200
	testing.expect(t, st.init(s, N, 5))
	st.h(s, 0)
	for q in 1 ..< N {st.cx(s, 0, q)}
	all_x, all_y, swapped: st.Pauli
	for q in 0 ..< N {
		st.put(&all_x, q, .X)
		st.put(&all_y, q, .Y)
		st.put(&swapped, q, .Y if q < 2 || q == 70 || q == 150 || q == 151 || q == 199 else .X)
	}
	testing.expect_value(t, st.expect(s, &all_x), 1)
	testing.expect_value(t, st.expect(s, &all_y), 1) // i^200
	testing.expect_value(t, st.expect(s, &swapped), -1) // i^6
	heads := 0
	for q in 0 ..< N {
		st.h(s, q)
		p: st.Pauli
		st.put(&p, q, .Z)
		minus, tossed := st.measure(s, &p)
		testing.expect(t, tossed == (q < N - 1))
		heads += int(minus)
	}
	testing.expect(t, heads & 1 == 0 && heads > 60 && heads < 140)
}

// A sheet on the engine: a stored Y and X survive two hits, the readings of all cells give the stored Z after healing.
@(test)
sheet_on_the_engine :: proc(t: ^testing.T) {
	s, p := new(st.State), new(sy.Pair_Healer)
	defer free(s)
	defer free(p)
	testing.expect(t, sy.pair_init(p, 5) && !sy.pair_init(p, 4) && !sy.pair_init(p, 19) && sy.pair_init(p, 5))
	for by in sy.Healer {
		for letter in ([3]st.Letter{.X, .Y, .Z}) {
			for minus in ([2]bool{false, true}) {
				testing.expect(t, st.init(s, 30, u64(letter)) && sy.heal_sheet(s, p, 3, by))
				message, turn := sy.stored(5, 3, letter), sy.stored(5, 3, .X if letter == .Z else .Z)
				sy.steer(s, &message, &turn, minus)
				hit: st.Pauli
				st.put(&hit, 3 + 7, .Y)
				st.put(&hit, 3 + 13, .X)
				st.apply(s, &hit)
				if letter == .Z {
					readings: [25]bool
					for q in 0 ..< 25 {
						one: st.Pauli
						st.put(&one, 3 + q, .Z)
						readings[q], _ = st.measure(s, &one)
					}
					got, ok := sy.read_stored(p, &p.flips, readings[:], by)
					testing.expect(t, ok && got == minus)
					continue
				}
				testing.expect(t, sy.heal_sheet(s, p, 3, by))
				testing.expect_value(t, st.expect(s, &message), -1 if minus else 1)
			}
		}
	}
}

// Whispering must lower the failures of X, Y, Z damage, and more of it lowers them further. The three kinds are equally common.
@(test)
whispering_helps :: proc(t: ^testing.T) {
	p := new(sy.Pair_Healer)
	defer free(p)
	sy.pair_init(p, 9)
	failed: [3]int
	flips, phases: [81]bool
	x, y, z := 0, 0, 0
	for shot in 0 ..< 6000 {
		sy.draw_hits(81, sy.shot_seed(3, shot), 1400, flips[:], phases[:])
		for c in 0 ..< 81 {
			x += int(flips[c] && !phases[c])
			y += int(flips[c] && phases[c])
			z += int(!flips[c] && phases[c])
		}
		sy.particles(&p.flips, flips[:], p.seen_f[:])
		sy.particles(&p.phases, phases[:], p.seen_p[:])
		for w, i in ([3]int{0, 1, 3}) {
			sy.heal_pair(p, .UNION, w)
			c1, h1 := sy.judge(&p.flips, flips[:], p.fix_f[:])
			c2, h2 := sy.judge(&p.phases, phases[:], p.fix_p[:])
			testing.expect(t, c1 && c2)
			failed[i] += int(h1 || h2)
		}
	}
	testing.expect(t, failed[0] > failed[1] + 100 && failed[1] > failed[2])
	for n in ([3]int{x, y, z}) {testing.expect(t, abs(n - 22_680) < 700)} // 6000 * 81 * 14 % / 3
}

// Lost cells: any square of d - 1 heals, half the lost cells are really wrong, and a full matcher says so.
@(test)
lost_cells_and_limits :: proc(t: ^testing.T) {
	k := new(Kit)
	defer free(k)
	sy.graph_init(&k.g, .FLIP, 9)
	lost_n, wrong_n := 0, 0
	for shot in 0 ..< 400 {
		sy.draw_lost(&k.g, sy.shot_seed(8, shot), 2000, k.mishaps[:], k.lost[:])
		for e in 0 ..< 81 {
			lost_n += int(k.lost[e])
			wrong_n += int(k.mishaps[e])
			testing.expect(t, k.lost[e] || !k.mishaps[e])
		}
		sy.particles(&k.g, k.mishaps[:], k.marks[:])
		sy.heal_union(&k.u, &k.g, k.marks[:], k.lost[:], k.fix[:])
		testing.expect(t, k.u.rounds == 0)
		for e in 0 ..< 81 {testing.expect(t, k.lost[e] || !k.fix[e])}
		testing.expect(t, sy.heal_match(&k.m, &k.g, k.marks[:], k.lost[:], k.fix[:]) && k.m.steps == 0)
	}
	testing.expect(t, abs(lost_n - 6480) < 400 && abs(wrong_n * 2 - lost_n) < 400)
	sy.graph_init(&k.g, .FLIP, 9, 9)
	for v in 0 ..< k.g.n_nodes {k.marks[v] = v < 255}
	testing.expect(t, sy.heal_match(&k.m, &k.g, k.marks[:], nil, k.fix[:]))
	k.marks[300] = true
	testing.expect(t, !sy.heal_match(&k.m, &k.g, k.marks[:], nil, k.fix[:]))
}

// Products of many rows on 200 qubits, multiplied here letter by letter, must have the sign the engine gives them.
@(test)
signs_of_long_products :: proc(t: ^testing.T) {
	// a * b = i^TURN * c, the letters as x + 2z: 1 is X, 2 is Z, 3 is Y.
	TURN := [4][4]int{{0, 0, 0, 0}, {0, 0, 3, 1}, {0, 1, 0, 3}, {0, 3, 1, 0}}
	N :: 200
	s := new(st.State)
	defer free(s)
	minuses := 0
	for round in 0 ..< 10 {
		seed := st.mix64(0x51C7_0000 + u64(round))
		st.init(s, N, seed)
		for i in 0 ..< 3000 {
			a, b := sy.below(seed, 3 * i, N), sy.below(seed, 3 * i + 1, N)
			switch sy.below(seed, 3 * i + 2, 3) {
			case 0:
				st.h(s, a)
			case 1:
				st.phase(s, a)
			case 2:
				if a != b {st.cx(s, a, b)}
			}
		}
		for trial in 0 ..< 20 {
			letters: [N]int
			turns := 0
			for k in 0 ..< N {
				if sy.below(seed, 20_000 + trial * N + k, 2) == 0 {continue}
				row := st.stabilizer(s, k)
				turns += 2 * int(row.minus)
				for q in 0 ..< N {
					l := int(row.x[q >> 6] >> uint(q & 63) & 1) + 2 * int(row.z[q >> 6] >> uint(q & 63) & 1)
					turns += TURN[letters[q]][l]
					letters[q] ~= l
				}
			}
			p: st.Pauli
			for l, q in letters {st.put(&p, q, st.Letter.X if l == 1 else .Z if l == 2 else .Y if l == 3 else .I)}
			testing.expect(t, turns & 1 == 0)
			testing.expect_value(t, st.expect(s, &p), 1 - turns & 2)
			minuses += turns >> 1 & 1
		}
	}
	testing.expect(t, minuses > 60 && minuses < 140)
}

// The sealed file: read back as written, and each kind of damage refused by the check meant for it.
@(test)
sealed_file :: proc(t: ^testing.T) {
	records, back: [3]cold.Receipt
	root := cold.CHAIN_SEED
	for &r, i in records {
		r.magic, r.epoch = cold.RECEIPT_MAGIC, u64(i + 1)
		r.root = cold.chain_root(root, &r)
		root = r.root
	}
	data: [cold.HEAD + 3 * cold.RECORD + cold.DIGEST]u8
	testing.expect_value(t, cold.encode(records[:], data[:]), len(data))
	n, fault := cold.decode(data[:], back[:])
	testing.expect(t, n == 3 && fault == .NONE && back == records)
	body := len(data) - cold.DIGEST
	for i in body ..< len(data) {
		data[i] ~= 1
		_, fault = cold.decode(data[:], back[:])
		testing.expect_value(t, fault, cold.Fault.DIGEST)
		data[i] ~= 1
	}
	data[cold.HEAD + 20] ~= 1
	cold.digest_of(data[:body], data[body:])
	_, fault = cold.decode(data[:], back[:])
	testing.expect_value(t, fault, cold.Fault.CHAIN)
	_, fault = cold.decode(data[:body], back[:])
	testing.expect_value(t, fault, cold.Fault.SIZE)
}

// The judge itself: it must notice a particle that was left behind, and a chain from rim to rim.
@(test)
the_judge_can_refuse :: proc(t: ^testing.T) {
	g := new(sy.Graph)
	defer free(g)
	for kind in sy.Kind {
		sy.graph_init(g, kind, 5)
		nothing, hits: [25]bool
		for e in 0 ..< 25 {
			hits[e] = true
			clean, _ := sy.judge(g, hits[:], nothing[:])
			testing.expect(t, !clean)
			clean, _ = sy.judge(g, hits[:], hits[:])
			testing.expect(t, clean)
			hits[e] = false
		}
		for i in 0 ..< 5 {hits[2 + 5 * i if kind == .FLIP else 10 + i] = true}
		clean, harmed := sy.judge(g, hits[:], nothing[:])
		testing.expect(t, clean && harmed)
	}
}
