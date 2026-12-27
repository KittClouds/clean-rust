// The pass marks of GATES.md. Everything measured goes into the result file under a name, and the first healings of every
// trial into a file of their own, so that the checker can work them out again without this program.
package main

import sy "../src"
import st "../stab"
import "../cold"
import "../exact"
import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"

Report :: struct {
	b:       strings.Builder,
	shots:   [dynamic]u8,
	failed:  int,
	checks:  int,
	records: [cold.MAX_RECORDS]cold.Receipt,
	n:       int,
	root:    u64,
}

put :: proc(r: ^Report, name: string, v: int) {fmt.sbprintf(&r.b, ",\n  \"%s\": %d", name, v)}
put_u :: proc(r: ^Report, name: string, v: u64) {fmt.sbprintf(&r.b, ",\n  \"%s\": %d", name, v)}
check :: proc(r: ^Report, ok: bool, what: string) {
	r.checks += 1
	if !ok {
		r.failed += 1
		if r.failed <= 20 {fmt.printfln("  FAILED %s", what)}
	}
}
seal :: proc(r: ^Report, receipt: cold.Receipt) {
	q := receipt
	q.magic, q.epoch = cold.RECEIPT_MAGIC, u64(r.n + 1)
	q.root = cold.chain_root(r.root, &q)
	r.root = q.root
	r.records[r.n] = q
	r.n += 1
}
gate :: proc(r: ^Report, name: string, was: int, text: string) {
	fmt.printfln("%s %s  %s", name, "PASS" if r.failed == was else "FAIL", text)
}
fold :: proc(h: ^u64, v: u64) {h^ = st.mix64(h^ ~ v)}

digest_state :: proc(s: ^st.State) -> (h: u64) {
	for q in 0 ..< s.n {
		for w in 0 ..< st.ROWS {
			if w & (st.HALF - 1) <= (s.n - 1) >> 6 {
				fold(&h, s.x[q][w])
				fold(&h, s.z[q][w])
			}
		}
	}
	for w in 0 ..= (s.n - 1) >> 6 {fold(&h, s.sign[st.HALF + w])}
	return
}

Gate_Op :: struct {
	what, a, b: int,
}
draw_op :: proc(seed: u64, i, n: int) -> (o: Gate_Op) {
	o.what = sy.below(seed, 3 * i, 6 if n > 1 else 4)
	o.a = sy.below(seed, 3 * i + 1, n)
	o.b = sy.below(seed, 3 * i + 2, max(n - 1, 1))
	if o.b >= o.a {o.b += 1}
	return
}
run_op :: proc(s: ^st.State, o: Gate_Op, back := false) {
	switch o.what {
	case 0:
		st.h(s, o.a)
	case 1:
		if back {st.phase_back(s, o.a)} else {st.phase(s, o.a)}
	case 2:
		if back {st.phase(s, o.a)} else {st.phase_back(s, o.a)}
	case 3:
		p: st.Pauli
		st.put(&p, o.a, .X)
		st.apply(s, &p)
	case 4:
		st.cx(s, o.a, o.b)
	case 5:
		st.cz(s, o.a, o.b)
	}
}
draw_pauli :: proc(seed: u64, n: int) -> (p: st.Pauli) {
	for q in 0 ..< n {st.put(&p, q, st.Letter(sy.below(seed, q, 4)))}
	p.minus = sy.below(seed, n, 2) == 1
	return
}

run_g1 :: proc(r: ^Report, s: ^st.State) {
	was := r.failed
	digest: u64
	certain := 0
	for circuit in 0 ..< 300 {
		seed := st.mix64(0x5101_0000 + u64(circuit))
		n := 1 + circuit & 1 + sy.below(seed, 0, 5)
		v: exact.Vector
		exact.init(&v, n)
		st.init(s, n, seed)
		for i in 0 ..< 60 {
			if i % 10 == 9 {
				p := draw_pauli(st.mix64(seed + u64(i)), n)
				value, length := exact.expect(&v, &p)
				e := st.expect(s, &p)
				check(r, value == i64(e) * length, "expectation")
				minus, tossed := st.measure(s, &p)
				check(r, tossed == (e == 0) && (tossed || minus == (e < 0)), "measurement")
				exact.project(&v, &p, minus)
				certain += int(!tossed)
				fold(&digest, u64(minus))
				continue
			}
			o := draw_op(seed, i + 1, n)
			run_op(s, o)
			switch o.what {
			case 0:
				exact.h(&v, o.a)
			case 1, 2:
				exact.turn(&v, o.a, o.what == 2)
			case 3:
				p: st.Pauli
				st.put(&p, o.a, .X)
				v = exact.apply(&v, &p)
			case 4:
				exact.cx(&v, o.a, o.b)
			case 5:
				exact.cz(&v, o.a, o.b)
			}
		}
		for k in 0 ..< n {
			p := st.stabilizer(s, k)
			value, length := exact.expect(&v, &p)
			check(r, value == length && length > 0, "stabilizer")
		}
		fold(&digest, digest_state(s))
	}
	put_u(r, "g1.digest", digest)
	put(r, "g1.certain", certain)
	seal(r, {gate = 1, shots = 300, digest = digest})
	gate(r, "SY-G1", was, fmt.tprintf("300 random circuits agree with the exact vectors; %d of 1800 measurements were certain", certain))
}

run_g2 :: proc(r: ^Report, s, zero: ^st.State) {
	was := r.failed
	N :: st.MAX_Q
	OPS :: 30_000
	seed := u64(0x5102_0001)
	st.init(zero, N, seed)
	st.init(s, N, seed)
	for i in 0 ..< OPS {run_op(s, draw_op(seed, i, N))}
	digest := digest_state(s)
	put_u(r, "g2.scrambled", digest)
	check(r, !st.same_state(s, zero), "scrambled")
	#reverse for _, i in ([OPS]u8{}) {run_op(s, draw_op(seed, i, N), true)}
	check(r, st.same_state(s, zero) && digest_state(s) == digest_state(zero), "the inverse circuit leads back")
	for i in 0 ..< OPS {run_op(s, draw_op(seed, i, N))}
	tossed_n := 0
	outcomes: u64
	for q in 0 ..< N {
		p: st.Pauli
		st.put(&p, q, .Z)
		minus, tossed := st.measure(s, &p)
		tossed_n += int(tossed)
		fold(&outcomes, u64(minus))
	}
	put(r, "g2.tossed", tossed_n)
	put_u(r, "g2.outcomes", outcomes)
	put_u(r, "g2.after", digest_state(s))
	seal(r, {gate = 2, shots = OPS, digest = outcomes})

	st.init(s, N, 7)
	st.h(s, 0)
	for q in 1 ..< N {st.cx(s, q - 1, q)}
	first := false
	for q in 0 ..< N {
		p: st.Pauli
		st.put(&p, q, .Z)
		minus, tossed := st.measure(s, &p)
		if q == 0 {first = minus} // chance decides once, for all
		check(r, minus == first && tossed == (q == 0), "GHZ")
	}

	// 511 pairs in a row. The state of qubit 0 hops from pair to pair and must come out at the end.
	arrived := 0
	for letter in ([3]st.Letter{.X, .Y, .Z}) {
		for minus in ([2]bool{false, true}) {
			st.init(s, 1023, st.mix64(u64(letter) << 1 + u64(minus)))
			start, turn, last: st.Pauli
			st.put(&start, 0, letter)
			st.put(&turn, 0, .X if letter == .Z else .Z)
			steer(s, &start, &turn, minus)
			for k in 0 ..< 511 {
				st.h(s, 2 * k + 1)
				st.cx(s, 2 * k + 1, 2 * k + 2)
			}
			for k in 0 ..< 511 {teleport(s, 2 * k, 2 * k + 1, 2 * k + 2)}
			st.put(&last, 1022, letter)
			ok := st.expect(s, &last) == (-1 if minus else 1)
			arrived += int(ok)
			check(r, ok, "511 teleports")
		}
	}
	put(r, "g2.arrived", arrived)
	gate(r, "SY-G2", was, fmt.tprintf("%d gates on 1,024 qubits and back; GHZ of 1,024; %d of 6 states arrive after 511 teleports", OPS, arrived))
}
steer :: sy.steer

// Moves the state of qubit a to qubit c, which shares a pair with b.
teleport :: proc(s: ^st.State, a, b, c: int) {
	st.cx(s, a, b)
	pa, pb, z, x: st.Pauli
	st.put(&pa, a, .X)
	st.put(&pb, b, .Z)
	st.put(&z, c, .Z)
	st.put(&x, c, .X)
	if minus, _ := st.measure(s, &pa); minus {st.apply(s, &z)}
	if minus, _ := st.measure(s, &pb); minus {st.apply(s, &x)}
}

Bench :: struct {
	p:                  sy.Pair_Healer,
	g:                  sy.Graph,
	mishaps, lost, fix: [sy.MAX_EDGES]bool,
	marks:              [sy.MAX_NODES]bool,
	phases:             [sy.MAX_CELLS]bool,
}

commute :: proc(a, b: ^st.Pauli) -> bool {
	odd := 0
	for q in 0 ..< sy.MAX_CELLS {odd += int(st.has(&a.x, q) && st.has(&b.z, q)) + int(st.has(&a.z, q) && st.has(&b.x, q))}
	return odd & 1 == 0
}

run_g3 :: proc(r: ^Report, k: ^Bench, s: ^st.State) {
	was := r.failed
	for d := 3; d <= sy.MAX_D; d += 2 {
		check(r, sy.pair_init(&k.p, d), "graphs")
		all := make([dynamic]st.Pauli)
		defer delete(all)
		for v in 0 ..< k.p.flips.checks {append(&all, sy.check_letters(&k.p.flips, v, 0), sy.check_letters(&k.p.phases, v, 0))}
		lx, lz := sy.stored(d, 0, .X), sy.stored(d, 0, .Z)
		check(r, len(all) == d * d - 1 && !commute(&lx, &lz), "number of checks, X against Z")
		for &a, i in all {
			check(r, commute(&a, &lx) && commute(&a, &lz), "stored letters commute with the checks")
			for &b in all[:i] {check(r, commute(&a, &b), "checks commute")}
		}
		// On the engine: d*d - 1 checks and one stored letter pin the state of d*d qubits, so they are independent.
		check(r, st.init(s, d * d, u64(d)) && sy.heal_sheet(s, &k.p, 0, .UNION), "prepare")
		for &a in all {check(r, st.expect(s, &a) == 1, "a check is violated")}
		check(r, st.expect(s, &lz) == 1 && st.expect(s, &lx) == 0, "stores |0>")
		for g in ([2]^sy.Graph{&k.p.flips, &k.p.phases}) {check(r, shortest_harm(g) == d, "distance")}
	}
	gate(r, "SY-G3", was, "d = 3 to 17: checks commute, all hold on the engine, shortest unseen chain is d")
}

// The least number of cells whose damage no check sees and which crosses the sheet: a way from one rim to the other.
shortest_harm :: proc(g: ^sy.Graph) -> int {
	way: [sy.MAX_NODES]int
	for e in 0 ..< g.cells {
		if g.b[e] == sy.RIM && sy.crosses(g, e) {way[g.a[e]] = 1}
	}
	best := max(int)
	for _ in 0 ..< g.cells {
		for e in 0 ..< g.cells {
			a, b := g.a[e], g.b[e]
			if b == sy.RIM {
				if way[a] != 0 && !sy.crosses(g, e) {best = min(best, way[a] + 1)}
				continue
			}
			if way[a] != 0 && (way[b] == 0 || way[b] > way[a] + 1) {way[b] = way[a] + 1}
			if way[b] != 0 && (way[a] == 0 || way[a] > way[b] + 1) {way[a] = way[b] + 1}
		}
	}
	return best
}

run_g4 :: proc(r: ^Report, k: ^Bench) {
	was := r.failed
	tried := 0
	for kind in sy.Kind {
		for d in ([3]int{3, 5, 7}) {
			sy.graph_init(&k.g, kind, d)
			k.mishaps = {}
			up_to(r, k, 0, d >> 1, &tried)
		}
	}
	put(r, "g4.tried", tried)
	seal(r, {gate = 4, shots = u32(tried)})
	gate(r, "SY-G4", was, fmt.tprintf("all %d ways to flip up to (d-1)/2 cells are healed by both, d = 3, 5, 7", tried))
}
up_to :: proc(r: ^Report, k: ^Bench, from, left: int, tried: ^int) {
	tried^ += 1
	sy.particles(&k.g, k.mishaps[:], k.marks[:])
	for by in sy.Healer {
		ok := sy.heal_one(&k.p, by, &k.g, k.marks[:], nil, k.fix[:])
		clean, harmed := sy.judge(&k.g, k.mishaps[:], k.fix[:])
		check(r, ok && clean && !harmed, "small damage")
	}
	if left == 0 {return}
	for e in from ..< k.g.n_edges {
		k.mishaps[e] = true
		up_to(r, k, e + 1, left - 1, tried)
		k.mishaps[e] = false
	}
}

// The repair of each of the 4,096 patterns of particles a sheet of d = 5 can show, for the checker.
all_patterns :: proc(r: ^Report, k: ^Bench) {
	sy.graph_init(&k.g, .FLIP, 5)
	for by in sy.Healer {
		for at in 0 ..< 4096 {
			for v in 0 ..< 12 {k.marks[v] = at >> uint(v) & 1 == 1}
			out: [4]u8
			check(r, sy.heal_one(&k.p, by, &k.g, k.marks[:], nil, k.fix[:]), "pattern")
			pack(out[:], k.fix[:25])
			append(&r.shots, ..out[:])
		}
	}
}

run_gates :: proc(dir: string, track, temp: ^mem.Tracking_Allocator) -> int {
	r := new(Report)
	defer free(r)
	r.root = cold.CHAIN_SEED
	r.b = strings.builder_make()
	r.shots = make([dynamic]u8)
	defer strings.builder_destroy(&r.b)
	defer delete(r.shots)
	k, s, t := new(Bench), new(st.State), new(st.State)
	defer free(k)
	defer free(s)
	defer free(t)
	run_g0(r, k, s, track, temp)
	run_g1(r, s)
	run_g2(r, s, t)
	run_g3(r, k, s)
	run_g4(r, k)
	all_patterns(r, k)
	if r.failed == 0 { // the long trials say nothing about a library that fails the short ones
		run_g7_squares(r, k)
		run_g8(r, k, s, t)
	}
	if r.failed == 0 {run_trials(r)}

	file := make([]u8, cold.size_for(r.n))
	defer delete(file)
	size := cold.encode(r.records[:r.n], file)
	back: [cold.MAX_RECORDS]cold.Receipt
	n, fault := cold.decode(file, back[:])
	check(r, size == len(file) && fault == .NONE && n == r.n, "sealed file")
	text := fmt.tprintf("{{\n  \"checks\": %d,\n  \"gates_failed\": %d,\n  \"records\": %d,\n  \"chain_head\": \"%016x\"%s\n}}\n", r.checks, r.failed, r.n, r.root, strings.to_string(r.b))
	ok := os.write_entire_file(fmt.tprintf("%s/synodia_run_raw.json", dir), transmute([]u8)text) == nil
	ok &&= os.write_entire_file(fmt.tprintf("%s/%s", dir, SNAPSHOT), file) == nil
	ok &&= os.write_entire_file(fmt.tprintf("%s/synodia_shots.bin", dir), r.shots[:]) == nil
	fmt.printfln("CHECKS=%d FAILED=%d RECORDS=%d CHAIN_HEAD=%016x", r.checks, r.failed, r.n, r.root)
	return 0 if ok && r.failed == 0 else 1
}

run_g0 :: proc(r: ^Report, k: ^Bench, s: ^st.State, track, temp: ^mem.Tracking_Allocator) {
	was := r.failed
	sy.graph_init(&k.g, .FLIP, 9, 3)
	st.init(s, 40, 1)
	before := track.total_allocation_count + temp.total_allocation_count
	n := 0
	for i in 0 ..< 10_000 {
		sy.draw_flips(&k.g, u64(i), 200, k.mishaps[:])
		sy.particles(&k.g, k.mishaps[:], k.marks[:])
		for by in sy.Healer {
			sy.heal_one(&k.p, by, &k.g, k.marks[:], nil, k.fix[:])
			_, harmed := sy.judge(&k.g, k.mishaps[:], k.fix[:])
			n += int(harmed)
		}
		run_op(s, draw_op(9, i, 40))
		p := draw_pauli(u64(i), 40)
		minus, _ := st.measure(s, &p)
		n += int(minus)
	}
	used := track.total_allocation_count + temp.total_allocation_count - before
	check(r, used == 0 && size_of(cold.Receipt) == 64, "heap use")
	put(r, "g0.allocations", int(used))
	put(r, "g0.seen", n)
	gate(r, "SY-G0", was, fmt.tprintf("allocations in 10,000 warm rounds: %d", used))
}
