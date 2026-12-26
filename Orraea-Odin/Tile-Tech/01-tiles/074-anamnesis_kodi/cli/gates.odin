package main

// The gates that run inside the program, and the raw numbers behind them for the independent check.

import "core:fmt"
import "core:mem"
import "core:strings"
import "core:math/bits"
import ak "../src"
import cold "../cold"

Gate :: struct {
	id:             string,
	checks, failed: int,
	first:          string,
}

check :: proc(g: ^Gate, ok: bool, what: string) {
	g.checks += 1
	if ok { return }
	if g.failed == 0 { g.first = what }
	g.failed += 1
}

Rng :: struct { s: u64 }

draw :: proc(r: ^Rng, below: int) -> int {
	r.s += 0x9e37_79b9_7f4a_7c15
	return int(u128(ak.mix(r.s, 0)) * u128(below) >> 64)
}

put_oct :: proc(b: ^strings.Builder, x: ak.Octava) {
	fmt.sbprintf(b, "[%d,%d,%d,%d]", x[0], x[1], x[2], x[3])
}

put_state :: proc(b: ^strings.Builder, st: ^ak.State) {
	fmt.sbprintf(b, "\"n\":%d,\"sde\":%d,\"amps\":[", st.n, st.sde)
	for i in 0..<1 << uint(st.n) {
		if i > 0 { fmt.sbprint(b, ",") }
		put_oct(b, st.amp[i])
	}
	fmt.sbprint(b, "]")
}

last :: proc(out: ^[dynamic]ak.Ak_Receipt_64) -> ak.Ak_Receipt_64 {
	return out[len(out) - 1]
}

CENSUS_STEPS :: [5]int{2, 4, 8, 12, 16}

gates_run :: proc(b: ^strings.Builder, receipts: ^[dynamic]ak.Ak_Receipt_64, track: ^mem.Tracking_Allocator, snapshot: string) -> int {
	g := [7]Gate{{id = "AK-G0"}, {id = "AK-G1"}, {id = "AK-G2"}, {id = "AK-G3"}, {id = "AK-G4"}, {id = "AK-G5"}, {id = "AK-G6"}}
	ch := ak.chain_init()
	fmt.sbprintf(b, "{{\n\"package\":\"anamnesis_kodi-a001\",\"authority\":\"proposed\",\"decision\":\"HOLD\",\n\"scope\":\"exact classical integer computation; no quantum hardware, no speedup claim, no claim against linear codes\",\n")
	g1_codes(b, &g[1], &ch, receipts)
	g2_recoherence(b, &g[2], &ch, receipts)
	g3_codebook(b, &g[3], &ch, receipts)
	g4_questions(b, &g[4], &ch, receipts)
	g4_fibers(b, &g[4], &ch, receipts)
	g5_witness(b, &g[5], &ch, receipts)
	g6_guards(b, &g[6], &ch, receipts)
	circuits(b, &g[6])
	arithmetic(b, &g[6])
	g6_snapshot(&g[6], receipts[:], snapshot)
	fmt.sbprint(b, "\"receipts\":[")
	for r, i in receipts {
		fmt.sbprintf(b, "%s\n  [%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d]", "," if i > 0 else "", r.result_u64, r.aux_u64, r.metric_num_i64, r.metric_den_i64,
			r.state_epoch, r.origin_root, r.syndrome_or_depth_u16, r.fiber_count_u16, r.ops_u32, u8(r.organ), u8(r.status), r.flags, r.magic)
	}
	fmt.sbprintf(b, "],\n\"seed\":%d,\n", ak.SEED)
	g0_memory(b, &g[0], track)
	fmt.sbprint(b, "\"gates\":[")
	bad := 0
	for x, i in g {
		fmt.sbprintf(b, "%s\n  {{\"gate\":\"%s\",\"in_program\":\"%s\",\"checks\":%d,\"failed\":%d,\"first_failure\":\"%s\"}}", "," if i > 0 else "", x.id, "PASS" if x.failed == 0 else "FAIL", x.checks, x.failed, x.first)
		fmt.printfln("%s %s %d checks, %d failed %s", x.id, "PASS" if x.failed == 0 else "FAIL", x.checks, x.failed, x.first)
		bad += x.failed
	}
	fmt.sbprint(b, "]\n}\n")
	return bad
}

g1_codes :: proc(b: ^strings.Builder, g: ^Gate, ch: ^ak.Chain, out: ^[dynamic]ak.Ak_Receipt_64) {
	for s, k in ak.STAB5 {
		p, ok := ak.pauli_parse(s)
		check(g, ok && p == ak.STAB5_MASK[k], "stabilizer masks and strings differ")
	}
	for p, k in ak.SYND5_LUT {
		for q, j in ak.SYND5_LUT { check(g, j == k || p != q, "two syndromes with the same repair") }
	}
	fmt.sbprint(b, "\"synd5\":[")
	for p, k in ak.SYND5_LUT { fmt.sbprintf(b, "%s[%d,%d]", "," if k > 0 else "", p.x, p.z) }
	// Phase-flip code: faults 0 = none, 3, 6, 9 = Z on qubit 0, 1, 2
	fmt.sbprint(b, "],\n\"phase3\":[")
	good, row := 0, 0
	for r in 0..<8 {
		for f in 0..<10 {
			p, _ := ak.fault_pauli(f, 3)
			t := ak.phase3_trial(r, p)
			if p.x == 0 {
				good += 1 if t.matching == 8 && t.status == (.OK_EXACT if f == 0 else .OK_REPAIRED) else 0
			} else if p.z == 0 {
				check(g, t.syndrome == 0 && t.status == .REFUSED_CORRUPTED, "a bit flip must slip past the phase checks and change the state")
			}
			if r == 1 && (p.x == 0 || f == 1) {
				append(out, ak.op_phase3(ch, r, p))
				check(g, last(out).status == t.status && int(last(out).syndrome_or_depth_u16) == t.syndrome, "phase3 receipt")
			}
			fmt.sbprintf(b, "%s\n  [%d,%d,%d,%d,\"%v\"]", "," if row > 0 else "", r, f, t.syndrome, t.matching, t.status)
			row += 1
		}
	}
	check(g, good == 32, "not all 32 phase faults repaired")
	// Perfect code: all 8 * 16 single faults
	good = 0
	fmt.sbprint(b, "],\n\"code5\":[")
	for r in 0..<8 {
		for f in 0..<16 {
			p, _ := ak.fault_pauli(f, 5)
			t := ak.code5_trial(r, p)
			good += 1 if t.matching == 32 && t.status == (.OK_EXACT if f == 0 else .OK_REPAIRED) else 0
			check(g, ak.SYND5_LUT[t.syndrome] == p, "a fault with the wrong syndrome")
			if r == 3 {
				append(out, ak.op_code5(ch, r, p))
				check(g, last(out).status == t.status && int(last(out).syndrome_or_depth_u16) == t.syndrome, "code5 receipt")
			}
			st: ak.State
			_, _ = ak.code5_encode(&st, r), ak.pauli_apply(&st, p)
			fmt.sbprintf(b, "%s\n  {{\"r\":%d,\"f\":%d,\"syndrome\":%d,\"matching\":%d,\"faulty\":{{", "," if r + f > 0 else "", r, f, t.syndrome, t.matching)
			put_state(b, &st)
			fmt.sbprint(b, "}}")
		}
	}
	check(g, good == 128, "not all 128 single faults repaired")
	// Two faults: always back in the code space, always with a wrong logical operation on top.
	fmt.sbprint(b, "],\n\"pairs5\":[")
	changed, row2 := 0, 0
	for f0 in 1..<16 {
		for f1 in f0 + 1..<16 {
			p0, _ := ak.fault_pauli(f0, 5)
			p1, _ := ak.fault_pauli(f1, 5)
			if (p0.x | p0.z) & (p1.x | p1.z) != 0 { continue }
			p := ak.Pauli{p0.x | p1.x, p0.z | p1.z}
			hurt := 0
			syn := 0
			for r in 0..<8 {
				st, want: ak.State
				_, _ = ak.code5_encode(&st, r), ak.code5_encode(&want, r)
				_ = ak.pauli_apply(&st, p)
				s, e := ak.code5_repair(&st)
				again, e2 := ak.code5_syndrome(&st)
				check(g, e == .OK_REPAIRED && s != 0 && e2 == .OK_EXACT && again == 0, "two faults must look like one and end in the code space")
				check(g, r == 0 || s == syn, "the syndrome depends on the logical state")
				syn = s
				hurt += 0 if ak.state_equal(&st, &want) else 1
			}
			if p == {3, 0} { check(g, syn == 9 && hurt == 8 && ak.SYND5_LUT[9] == {0, 8}, "XXIII must be taken for IIIZI and damage all eight states") }
			changed += hurt
			fmt.sbprintf(b, "%s[%d,%d,%d,%d]", "," if row2 > 0 else "", p.x, p.z, syn, hurt)
			row2 += 1
		}
	}
	check(g, row2 == 90 && changed > 0, "there are 90 double faults")
	for r in 0..<2 {
		append(out, ak.op_code5(ch, r, {3, 0}))
		check(g, last(out).status == .REFUSED_CORRUPTED && last(out).syndrome_or_depth_u16 == 9 && last(out).metric_den_i64 == 0, "XXIII receipt")
	}
	fmt.sbprint(b, "],\n")
}

g2_recoherence :: proc(b: ^strings.Builder, g: ^Gate, ch: ^ak.Chain, out: ^[dynamic]ak.Ak_Receipt_64) {
	fmt.sbprint(b, "\"recoherence\":[")
	row := 0
	for mode in ak.Recoherence_Mode {
		for f in 0..<16 {
			p, _ := ak.fault_pauli(f, 5)
			t := ak.recoherence_run(f, mode)
			check(g, !ak.refused(t.status), "recoherence run refused")
			check(g, ak.SYND5_LUT[t.syndrome] == p, "wrong syndrome inside the six-qubit state")
			switch mode {
			case .RAW:       check(g, t.den == 16 && t.d0 == (0 if p.z != 0 else 16), "without repair: 0 of 16 after a Z or Y fault, 16 of 16 after an X fault")
			case .REPAIRED:  check(g, t.den == 16 && t.d0 == 16, "after repair: 16 of 16")
			case .PROJECTED: check(g, t.den == 32 && t.d0 == 16, "after projection: 16 of 32")
			}
			if f == 2 || f == 3 { check(g, t.syndrome == (13 if f == 2 else 5), "YIIII has syndrome 13, ZIIII has 5") }
			if f < 4 {
				append(out, ak.op_recoherence(ch, f, mode))
				check(g, last(out).status == t.status && last(out).metric_num_i64 == t.d0 && last(out).metric_den_i64 == t.den, "recoherence receipt")
			}
			fmt.sbprintf(b, "%s\n  [%d,\"%v\",%d,%d,%d,\"%v\"]", "," if row > 0 else "", f, mode, t.d0, t.den, t.syndrome, t.status)
			row += 1
		}
	}
	fmt.sbprint(b, "],\n")
	st: ak.State
	_, _ = ak.recoherence_start(&st), ak.apply_pauli_str(&st, "ZIIII", 1)
	kept := st
	check(g, ak.recoherence_project(&st) == .REFUSED_NON_UNITARY && st == kept, "a faulty partner has no part in |0_L>")
}

flips_toward :: proc(from, to: u64, count: int) -> u64 {
	w, left := from, from ~ to
	for _ in 0..<count {
		low := left & (~left + 1)
		w ~= low
		left ~= low
	}
	return w
}

draw_cells :: proc(r: ^Rng, count: int) -> (m: u64) {
	for int(bits.count_ones(m)) < count { m |= 1 << uint(draw(r, 64)) }
	return m
}

g3_codebook :: proc(b: ^strings.Builder, g: ^Gate, ch: ^ak.Chain, out: ^[dynamic]ak.Ak_Receipt_64) {
	want_d := [5]int{1, 3, 16, 14, 15}
	want_pair := [5][2]int{{}, {}, {100, 117}, {95, 125}, {99, 181}}
	books: [5]ak.Codebook // at 2 and 4 steps many pairs share the minimum; the Python check compares which comes first
	r := Rng{0xAC1_0003}
	fmt.sbprint(b, "\"census\":[")
	for steps, k in CENSUS_STEPS {
		c := ak.census_run(&books[k], steps)
		check(g, c.status == .OK_EXACT && c.pairs == 32640 && c.reversal_errors == 0, "census incomplete or a reversal failed")
		check(g, c.d_min == want_d[k] && c.radius == (want_d[k] - 1) >> 1, "wrong smallest distance")
		check(g, k < 2 || c.pair == want_pair[k], "wrong pair at the smallest distance")
		append(out, ak.op_census(ch, &books[k], steps))
		check(g, last(out).status == .OK_EXACT && last(out).metric_num_i64 == i64(want_d[k]), "census receipt")
		fmt.sbprintf(b, "%s\n  {{\"steps\":%d,\"d_min\":%d,\"radius\":%d,\"pair\":[%d,%d],\"pairs_at_min\":%d,\"reversal_errors\":%d,\"words\":[", "," if k > 0 else "", steps, c.d_min, c.radius, c.pair[0], c.pair[1], c.pairs_at_min, c.reversal_errors)
		for w, o in books[k] { fmt.sbprintf(b, "%s%d", "," if o > 0 else "", w) }
		fmt.sbprint(b, "]}")
		// d_min flips turn one codeword into another. The quick check then names the wrong origin with full confidence.
		x, y := c.pair[0], c.pair[1]
		forged := flips_toward(books[k][x], books[k][y], c.d_min)
		o, status := ak.tier1_origin(forged, steps)
		check(g, status == .OK_UNIQUE_ORIGIN && o == y, "d_min flips must forge the neighbour")
		append(out, ak.op_tier1(ch, forged, steps))
		check(g, last(out).status == .OK_UNIQUE_ORIGIN && last(out).result_u64 == u64(y), "tier 1 receipt")
	}
	fmt.sbprint(b, "],\n")
	for _ in 0..<400 {
		w := ak.mix(r.s, u64(draw(&r, 1 << 30)))
		n := draw(&r, 65)
		check(g, ak.lattice_backward(ak.lattice_forward(w, n), n) == w && ak.lattice_forward(ak.lattice_backward(w, n), n) == w, "running back does not undo running forward")
	}
	// radius flips from every codeword straight toward every other one, the worst direction there is
	wrong := 0
	for k in 2..<5 {
		radius := (want_d[k] - 1) >> 1
		for x in 0..<ak.ORIGINS {
			for y in 0..<ak.ORIGINS {
				if x == y { continue }
				d := ak.codebook_decode(&books[k], flips_toward(books[k][x], books[k][y], radius), radius)
				wrong += 0 if d.origin == x && d.ties == 1 && d.status == .OK_REPAIRED && d.distance == radius else 1
			}
		}
	}
	check(g, wrong == 0, "a word within the radius was not repaired")
	fmt.sbprintf(b, "\"toward_neighbours\":{{\"tried\":%d,\"wrong\":%d}},\n", 3 * 256 * 255, wrong)
	tie := flips_toward(books[2][100], books[2][117], 8)
	append(out, ak.op_decode(ch, &books[2], tie, 7))
	check(g, last(out).status == .REFUSED_AMBIGUOUS_TIE && last(out).fiber_count_u16 >= 2 && last(out).syndrome_or_depth_u16 == 8 && last(out).result_u64 == 0, "8 flips between 100 and 117 must end in a refused tie")
	append(out, ak.op_decode(ch, &books[2], flips_toward(books[2][100], books[2][117], 7), 7))
	check(g, last(out).status == .OK_REPAIRED && last(out).result_u64 == 100, "7 flips at 8 steps")
	append(out, ak.op_decode(ch, &books[4], flips_toward(books[4][99], books[4][181], 7), 7))
	check(g, last(out).status == .OK_REPAIRED && last(out).result_u64 == 99, "7 flips at 16 steps")
	slip := flips_toward(books[4][99], books[4][181], 8)
	append(out, ak.op_decode(ch, &books[4], slip, 7))
	check(g, last(out).status == .OK_REPAIRED && last(out).result_u64 == 181, "8 flips from 99 must be repaired to the neighbour 181")
	_, t1 := ak.tier1_origin(slip, 16)
	check(g, t1 == .REFUSED_CORRUPTED, "the quick check must see that this word is damaged")
	// Random damage for the Python check
	taken := CENSUS_STEPS
	seen: [ak.Status]int
	fmt.sbprint(b, "\"decodes\":[")
	for i in 0..<400 {
		k, x := draw(&r, 5), draw(&r, 256)
		w := books[k][x] ~ draw_cells(&r, draw(&r, 20))
		if i & 3 == 0 { w = flips_toward(books[k][x], books[k][draw(&r, 256)], draw(&r, 16)) }
		radius := (want_d[k] - 1) >> 1
		d := ak.codebook_decode(&books[k], w, radius)
		o, s := ak.tier1_origin(w, taken[k])
		seen[d.status] += 1
		fmt.sbprintf(b, "%s\n  [%d,%d,%d,%d,%d,%d,\"%v\",%d,\"%v\"]", "," if i > 0 else "", k, w, radius, d.origin, d.distance, d.ties, d.status, o, s)
	}
	check(g, seen[.OK_EXACT] > 5 && seen[.OK_REPAIRED] > 20 && seen[.REFUSED_AMBIGUOUS_TIE] > 20 && seen[.REFUSED_CORRUPTED] > 20, "random damage does not cover all answers")
	fmt.sbprint(b, "],\n")
}

put_questions :: proc(b: ^strings.Builder, p: ^ak.Question_Set, comma: bool) -> (e, gr, f: int) {
	s1, s2, s3: ak.Status
	e, s1 = ak.exact_minimax_depth(p)
	gr, s2 = ak.greedy_worst_depth(p)
	f, s3 = ak.fixed_worst_depth(p)
	fmt.sbprint(b, ",\n  {\"signatures\":[" if comma else "\n  {\"signatures\":[")
	for i in 0..<p.m { fmt.sbprintf(b, "%s%d", "," if i > 0 else "", p.signature[i]) }
	fmt.sbprintf(b, "],\"n\":%d,\"exact\":%d,\"greedy\":%d,\"fixed\":%d,\"status\":[\"%v\",\"%v\",\"%v\"]}}", p.n, e, gr, f, s1, s2, s3)
	return e, gr, f
}

g4_questions :: proc(b: ^strings.Builder, g: ^Gate, ch: ^ak.Chain, out: ^[dynamic]ak.Ak_Receipt_64) {
	r := Rng{0xAC1_0004}
	broken, better, order := 0, 0, 0
	fmt.sbprint(b, "\"questions\":[")
	for i in 0..<500 {
		p := ak.Question_Set{m = 6 + draw(&r, 5), n = 5 + draw(&r, 4)}
		for k in 0..<p.m {
			for {
				p.signature[k] = u16(draw(&r, 1 << uint(p.n)))
				fresh := true
				for j in 0..<k { fresh &= p.signature[j] != p.signature[k] }
				if fresh { break }
			}
		}
		e, gr, f := put_questions(b, &p, i > 0)
		check(g, e <= gr && e <= f && int(1) << uint(e) >= p.m, "the best tree is worse than another one, or too good to be true")
		order += 1 if gr > f else 0
		broken += 1 if e > gr || gr > f else 0
		better += 1 if gr > e else 0
	}
	check(g, broken == 0, "exact <= greedy <= fixed broken among the 500")
	check(g, better > 0, "greedy never lost among the 500")
	// Greedy needs 4 questions, 3 are enough.
	w := ak.Question_Set{m = 8, n = 6}
	copy(w.signature[:], []u16{24, 37, 16, 58, 11, 12, 15, 63})
	e, gr, _ := put_questions(b, &w, true)
	check(g, e == 3 && gr == 4, "the known case where greedy loses")
	append(out, ak.op_minimax(ch, &w))
	check(g, last(out).status == .OK_EXACT && last(out).result_u64 == 3 && last(out).aux_u64 & 255 == 4, "minimax receipt")
	// greedy <= fixed is a habit and not a law: here the fixed order needs 4 questions and greedy 5.
	x := ak.Question_Set{m = 10, n = 6}
	copy(x.signature[:], []u16{38, 42, 1, 12, 32, 13, 34, 51, 20, 8})
	f: int
	e, gr, f = put_questions(b, &x, true)
	check(g, e == 4 && gr == 5 && f == 4, "the known case where greedy loses to the fixed order")
	append(out, ak.op_minimax(ch, &x))
	x.signature[3] = x.signature[7] // cannot be told apart
	_, _, _ = put_questions(b, &x, true)
	append(out, ak.op_minimax(ch, &x))
	check(g, last(out).status == .REFUSED_FIBER_OPEN, "two equal candidates cannot be separated")
	fmt.sbprintf(b, "],\n\"question_totals\":{{\"cases\":500,\"violations\":%d,\"greedy_above_fixed\":%d,\"greedy_above_exact\":%d}},\n", broken, order, better)
}

g4_fibers :: proc(b: ^strings.Builder, g: ^Gate, ch: ^ak.Chain, out: ^[dynamic]ak.Ak_Receipt_64) {
	r := Rng{0xAC1_0005}
	book: ak.Codebook
	_ = ak.codebook_fill(&book, 4)
	sound, open := 0, 0
	fmt.sbprint(b, "\"fibers\":[")
	for i in 0..<48 {
		origin := draw(&r, 256)
		erased := draw_cells(&r, 10)
		if i >= 32 { // erase everything that separates the origin from a near neighbour, so the fiber stays open
			for {
				origin = draw(&r, 256)
				erased = 0
				for o in 0..<256 {
					d := book[origin] ~ book[o]
					if o != origin && int(bits.count_ones(erased | d)) <= 10 { erased |= d }
				}
				if erased != 0 { break }
			}
			for int(bits.count_ones(erased)) < 10 { erased |= draw_cells(&r, 1) }
		}
		f := ak.past_fiber(book[origin] & ~erased, erased, 4)
		check(g, f.tried == 1024, "10 erased cells have 1024 fillings")
		if i < 32 {
			sound += 1 if ak.fiber_has(&f, origin) else 0
		} else {
			check(g, ak.fiber_has(&f, origin) && f.count > 1 && f.status == .REFUSED_FIBER_OPEN, "an open fiber was not reported")
		}
		open += 1 if f.count > 1 else 0
		same := true
		for w, o in book { same &= ak.fiber_has(&f, o) == ((w ~ book[origin]) & ~erased == 0) }
		check(g, same, "the fiber differs from the codewords that agree on the cells left")
		append(out, ak.op_fiber(ch, book[origin] & ~erased, erased, 4))
		check(g, int(last(out).fiber_count_u16) == f.count && (f.count > 1 || last(out).result_u64 == u64(origin)), "fiber receipt")
		fmt.sbprintf(b, "%s\n  {{\"origin\":%d,\"erased\":%d,\"count\":%d,\"status\":\"%v\",\"depth\":%d,\"fits\":[", "," if i > 0 else "", origin, erased, f.count, f.status, last(out).syndrome_or_depth_u16)
		first := true
		for o in 0..<256 {
			if !ak.fiber_has(&f, o) { continue }
			fmt.sbprintf(b, "%s%d", "" if first else ",", o)
			first = false
		}
		fmt.sbprint(b, "]}")
	}
	check(g, sound == 32, "the true origin is missing from a fiber")
	fmt.sbprintf(b, "],\n\"fiber_totals\":{{\"random\":32,\"sound\":%d,\"open_of_48\":%d}},\n", sound, open)
	f := ak.past_fiber(book[7] ~ (1 << 63 | 1 << 40), 0, 4)
	check(g, f.count == 0 && f.status == .REFUSED_CORRUPTED, "damage outside the erased cells must leave no origin")
}

g5_witness :: proc(b: ^strings.Builder, g: ^Gate, ch: ^ak.Chain, out: ^[dynamic]ak.Ak_Receipt_64) {
	want := [ak.Witness_Mode][ak.Basis]i64{.BRANCHED = {.Z = 2, .X = 1, .Y = 1}, .SCRAMBLED = {.Z = 1, .X = 2, .Y = 1}, .PARITY = {.Z = 1, .X = 1, .Y = 1}}
	fmt.sbprint(b, "\"witness\":{")
	for mode in ak.Witness_Mode {
		st: ak.State
		check(g, ak.witness_prepare(&st, mode) == .OK_EXACT, "cannot prepare the witness state")
		fmt.sbprintf(b, "%s\n \"%v\":{{\"halves\":[", "," if mode != .BRANCHED else "", mode)
		for m in 1..=ak.FRAGMENTS {
			fmt.sbprint(b, ",[" if m > 1 else "[")
			for basis in ak.Basis {
				h, e := ak.basis_agreement(&st, m, basis)
				check(g, e == .OK_EXACT && h == want[mode][basis], "wrong agreement of a fragment with S")
				if m == 1 || m == ak.FRAGMENTS {
					append(out, ak.op_basis(ch, mode, m, basis))
					check(g, last(out).status == .OK_EXACT && last(out).metric_num_i64 == h && last(out).metric_den_i64 == 2, "basis receipt")
				}
				fmt.sbprintf(b, "%s%d", "," if basis != .Z else "", h)
			}
			fmt.sbprint(b, "]")
		}
		fmt.sbprint(b, "],\"any_five_know_nothing\":[")
		for m in 1..=ak.FRAGMENTS {
			nothing, e := ak.five_know_nothing(&st, m)
			check(g, e == .OK_EXACT && nothing == (mode == .PARITY), "five fragments together: nothing for PARITY, something otherwise")
			fmt.sbprintf(b, "%s%v", "," if m > 1 else "", nothing)
		}
		six := ak.all_six_know(&st)
		check(g, six == (mode == .PARITY), "the parity of all six fragments must equal S for PARITY only")
		fmt.sbprintf(b, "],\"parity_of_six_is_s\":%v}}", six)
	}
	fmt.sbprint(b, "},\n")
}

g6_guards :: proc(b: ^strings.Builder, g: ^Gate, ch: ^ak.Chain, out: ^[dynamic]ak.Ak_Receipt_64) {
	st: ak.State
	_ = ak.code5_encode(&st, 1)
	caught := 0
	for i in 0..<32 {
		for k in 0..<4 {
			for d in ([2]i64{1, -1}) {
				x := st
				x.amp[i][k] += d
				_, e := ak.code5_repair(&x)
				caught += int(e == .REFUSED_NON_UNITARY || e == .REFUSED_CORRUPTED)
			}
		}
	}
	check(g, caught == 256, "a changed coefficient was accepted")
	// Signs keep the norm; here the stabilizers see them.
	signs := 0
	for i in 0..<32 {
		x := st
		x.amp[i] = -x.amp[i]
		check(g, ak.check_state_admissible(&x) == .OK_EXACT, "a sign was expected to pass the norm check")
		_, e := ak.code5_repair(&x)
		signs += int(e == .REFUSED_CORRUPTED)
	}
	check(g, signs == 32, "a state outside the code was accepted")
	for sde in ([4]i32{62, 63, -1, max(i32)}) {
		x := st
		x.sde = sde
		_, e := ak.code5_repair(&x)
		check(g, e == .REFUSED_OVERFLOW, "exponent out of range accepted")
	}
	for big in ([3]i64{ak.SAFE_M_I128 + 1, -ak.SAFE_M_I128 - 1, min(i64)}) {
		x := st
		x.amp[5][2] = big
		kept := x
		_, e := ak.code5_repair(&x)
		check(g, e == .REFUSED_OVERFLOW && x == kept, "coefficient out of range accepted")
		check(g, ak.apply_H(&x, 0) == .REFUSED_OVERFLOW && ak.pauli_apply(&x, {1, 0}) == .REFUSED_OVERFLOW && x == kept, "a gate took a coefficient out of range")
	}
	odd := ak.State{n = 1, sde = 1} // |1 + zeta|^2 = 2 + sqrt(2)
	odd.amp[0] = {1, 1, 0, 0}
	check(g, ak.check_state_admissible(&odd) == .REFUSED_NON_UNITARY, "the norm check overlooks the sqrt(2) part")
	top := ak.State{n = 2, sde = 61}
	top.amp[0], top.amp[1] = {1 << 30, 0, 0, 0}, {1 << 30, 0, 0, 0}
	check(g, ak.check_state_admissible(&top) == .OK_EXACT, "exponent 61 must be accepted")
	top.amp[0][0] += 1
	kept := top
	check(g, ak.apply_H(&top, 0) == .REFUSED_OVERFLOW && top == kept, "a refused H changed the state")
	y := st
	check(g, ak.apply_CNOT(&y, 2, 2) == .REFUSED_NON_UNITARY && ak.apply_H(&y, 5) == .REFUSED_OVERFLOW && ak.apply_X(&y, -1) == .REFUSED_OVERFLOW && ak.apply_Z(&y, 7) == .REFUSED_OVERFLOW && ak.apply_CNOT(&y, 5, 0) == .REFUSED_OVERFLOW && ak.apply_CNOT(&y, 0, 5) == .REFUSED_OVERFLOW, "bad gate argument accepted")
	check(g, ak.apply_pauli_str(&y, "XXXXXX") == .REFUSED_OVERFLOW && ak.apply_pauli_str(&y, "XQ") == .REFUSED_OVERFLOW && ak.apply_pauli_str(&y, "X", 7) == .REFUSED_OVERFLOW && ak.apply_pauli_str(&y, "X", -1) == .REFUSED_OVERFLOW, "bad Pauli string accepted")
	_, e1 := ak.code5_repair(&y, 1)
	_, e2 := ak.phase3_repair(&y)
	check(g, e1 == .REFUSED_OVERFLOW && e2 == .REFUSED_OVERFLOW && y == st, "a code on qubits that are not there")
	check(g, ak.state_init(&y, 8) == .REFUSED_OVERFLOW && ak.state_init(&y, 2, 4) == .REFUSED_OVERFLOW, "bad size accepted")
	_ = ak.state_init(&y, 5)
	_, e1 = ak.code5_syndrome(&y)
	check(g, e1 == .REFUSED_CORRUPTED, "|00000> is no code word")
	book: ak.Codebook
	for steps in ([2]int{-1, 65}) {
		append(out, ak.op_census(ch, &book, steps))
		check(g, last(out).status == .REFUSED_OVERFLOW, "bad number of steps accepted")
		append(out, ak.op_tier1(ch, 0, steps))
		check(g, last(out).status == .REFUSED_OVERFLOW, "bad number of steps accepted")
		append(out, ak.op_fiber(ch, 0, 1, steps))
		check(g, last(out).status == .REFUSED_OVERFLOW, "bad number of steps accepted")
	}
	append(out, ak.op_fiber(ch, 0, 0x1FFF, 4))
	check(g, last(out).status == .REFUSED_OVERFLOW, "13 erased cells accepted")
	append(out, ak.op_recoherence(ch, 16, .RAW))
	check(g, last(out).status == .REFUSED_OVERFLOW, "fault 16 accepted")
	append(out, ak.op_basis(ch, .PARITY, 7, .Z))
	check(g, last(out).status == .REFUSED_OVERFLOW, "fragment 7 accepted")
	for bad in ([4]ak.Question_Set{{m = 0, n = 3}, {m = 13, n = 3}, {m = 3, n = -1}, {m = 3, n = 17}}) {
		q := bad
		append(out, ak.op_minimax(ch, &q))
		check(g, last(out).status == .REFUSED_OVERFLOW, "bad size of a question set accepted")
	}
	// No operation gets this large, so the guard is called directly.
	spare := ak.chain_init()
	for v in ([4][2]int{{65536, 0}, {0, 65536}, {-1, 0}, {0, -1}}) {
		big := ak.emit(&spare, .DYN_CODEBOOK, .OK_EXACT, 1, 1, 1, 1, v[0], v[1], 0)
		check(g, big.status == .REFUSED_OVERFLOW && big.result_u64 == 0 && big.metric_num_i64 == 0 && big.syndrome_or_depth_u16 == 0 && big.fiber_count_u16 == 0, "a count was cut to 16 bits")
	}
	fmt.sbprintf(b, "\"guards\":{{\"single_changes_tried\":256,\"caught\":%d,\"sign_changes_tried\":32,\"signs_caught\":%d}},\n", caught, signs)
}

// Random circuits for the Python replay.
circuits :: proc(b: ^strings.Builder, g: ^Gate) {
	r := Rng{0xAC1_0001}
	fmt.sbprint(b, "\"circuits\":[")
	for c in 0..<70 {
		n := 1 + draw(&r, 7)
		st: ak.State
		first := draw(&r, 1 << uint(n))
		_ = ak.state_init(&st, n, first)
		fmt.sbprintf(b, "%s\n {{\"start\":%d,\"gates\":[", "," if c > 0 else "", first)
		count := 4 + draw(&r, 20)
		for i in 0..<count {
			kind, q := draw(&r, 6), draw(&r, n)
			t := 0
			if n > 1 { t = q + 1 + draw(&r, n - 1) }
			if t >= n { t -= n }
			if kind == 3 && n == 1 { kind = 0 }
			e: ak.Status
			switch kind {
			case 0: e = ak.apply_H(&st, q)
			case 1: t = 1 + draw(&r, 7); e = ak.apply_phase(&st, q, t)
			case 2: e = ak.apply_X(&st, q)
			case 3: e = ak.apply_CNOT(&st, q, t)
			case 4: e = ak.apply_Z(&st, q)
			case 5: q, t = draw(&r, 1 << uint(n)), draw(&r, 1 << uint(n)); e = ak.pauli_apply(&st, {u8(q), u8(t)})
			}
			check(g, e == .OK_EXACT, "a gate refused a good state")
			fmt.sbprintf(b, "%s[%d,%d,%d]", "," if i > 0 else "", kind, q, t)
		}
		check(g, ak.check_state_admissible(&st) == .OK_EXACT, "a circuit lost its norm")
		fmt.sbprint(b, "],")
		put_state(b, &st)
		fmt.sbprint(b, "}")
	}
	fmt.sbprint(b, "],\n")
}

// Comparator and ring products on values up to the stated limits, for the Python check.
arithmetic :: proc(b: ^strings.Builder, g: ^Gate) {
	r := Rng{0xAC1_0002}
	fmt.sbprint(b, "\"comparisons\":[")
	pu, pv := i64(1), i64(1) // best approximations of sqrt(2): pu over pv, the hardest cases
	for i in 0..<400 {
		c: [4]i64
		if i < 80 {
			if i & 1 == 0 && i > 0 && pu < 1 << 61 { pu, pv = pu + pv << 1, pu + pv }
			c = {pu, 0, 0, pv} if i & 1 == 0 else {0, pv, pu, 0}
		} else {
			lim := uint(4 + draw(&r, 60))
			for &x in c { x = i64(ak.mix(r.s, u64(draw(&r, 1 << 30)))) >> (64 - lim) }
			if i & 7 == 0 { c[2], c[3] = c[0], c[1] }
		}
		s, ok := ak.cmp_zsqrt2(c[0], c[1], c[2], c[3])
		back, ok2 := ak.cmp_zsqrt2(c[2], c[3], c[0], c[1])
		check(g, ok == ok2 && s == -back, "comparison is not antisymmetric")
		fmt.sbprintf(b, "%s\n  [%d,%d,%d,%d,%d,%v]", "," if i > 0 else "", c[0], c[1], c[2], c[3], s, ok)
	}
	fmt.sbprint(b, "],\n\"products\":[")
	for i in 0..<200 {
		x, y: ak.Octava
		for k in 0..<4 {
			lim := ak.SAFE_M_I128 if i < 100 else 9
			x[k] = i64(draw(&r, int(lim) * 2 + 1)) - lim
			y[k] = i64(draw(&r, int(lim) * 2 + 1)) - lim
			if i < 16 { x[k], y[k] = lim if i >> uint(k) & 1 == 0 else -lim, lim }
		}
		p, s := ak.oct_mul(x, y), ak.oct_mul_sqrt2(x)
		u, v := ak.oct_norm_sq(x)
		check(g, ak.oct_is_div_sqrt2(s) && ak.oct_div_sqrt2(s) == x, "division does not undo the product with sqrt(2)")
		check(g, ak.oct_mul_z(ak.oct_mul_z(ak.oct_mul_z(ak.oct_mul_z(x)))) == -x, "zeta^4 is not -1")
		fmt.sbprintf(b, "%s\n  [", "," if i > 0 else "")
		for o, k in ([5]ak.Octava{x, y, p, s, ak.oct_conj(x)}) {
			if k > 0 { fmt.sbprint(b, ",") }
			put_oct(b, o)
		}
		fmt.sbprintf(b, ",[%d,%d],%v]", u, v, ak.oct_is_div_sqrt2(x))
	}
	fmt.sbprint(b, "],\n")
}

g6_snapshot :: proc(g: ^Gate, receipts: []ak.Ak_Receipt_64, path: string) {
	check(g, cold.save(path, ak.SEED, receipts), "cannot save the snapshot")
	back := make([]ak.Ak_Receipt_64, len(receipts))
	defer delete(back)
	n, v := cold.load(path, ak.SEED, back)
	check(g, v == .OK && n == len(receipts), "the snapshot does not load")
	same := true
	for r, i in receipts { same &= r == back[i] }
	check(g, same, "a reloaded receipt differs")
	_, other := cold.load(path, ak.SEED + 1)
	check(g, other == .HEADER, "a foreign seed was accepted")
}

g0_memory :: proc(b: ^strings.Builder, g: ^Gate, track: ^mem.Tracking_Allocator) {
	check(g, size_of(ak.Ak_Receipt_64) == 64 && align_of(ak.Ak_Receipt_64) == 64, "receipt layout")
	book: ak.Codebook
	_ = ak.codebook_fill(&book, 16)
	q := ak.Question_Set{m = 8, n = 6}
	copy(q.signature[:], []u16{24, 37, 16, 58, 11, 12, 15, 63})
	ch := ak.chain_init()
	x: u64
	context.temp_allocator = context.allocator // a hidden temporary would count too
	before := track.total_allocation_count
	for i in 0..<10_000 {
		r: ak.Ak_Receipt_64
		switch i % 9 {
		case 0: r = ak.op_phase3(&ch, i, {0, 2})
		case 1: r = ak.op_code5(&ch, i, {4, 4})
		case 2: r = ak.op_recoherence(&ch, i & 15, ak.Recoherence_Mode(i % 3))
		case 3: r = ak.op_census(&ch, &book, 16)
		case 4: r = ak.op_decode(&ch, &book, book[i & 255] ~ 0x7F, 7)
		case 5: r = ak.op_tier1(&ch, book[i & 255], 16)
		case 6: r = ak.op_fiber(&ch, book[i & 255] & ~u64(0x3FF), 0x3FF, 16)
		case 7: r = ak.op_minimax(&ch, &q)
		case 8: r = ak.op_basis(&ch, .PARITY, 1 + i % 6, ak.Basis(i & 1))
		}
		check(g, !ak.refused(r.status), "a hot call was refused")
		x ~= r.origin_root
	}
	allocs := track.total_allocation_count - before
	check(g, allocs == 0, "a hot call allocated")
	check(g, len(track.allocation_map) == 0, "memory leaked")
	check(g, len(track.bad_free_array) == 0, "bad free")
	check(g, track.total_allocation_count > 0, "the tracking allocator saw nothing at all")
	fmt.sbprintf(b, "\"memory\":{{\"receipt_bytes\":%d,\"hot_calls\":10000,\"hot_allocations\":%d,\"leaks\":%d,\"bad_frees\":%d,\"hot_chain\":%d}},\n",
		size_of(ak.Ak_Receipt_64), allocs, len(track.allocation_map), len(track.bad_free_array), x)
}
