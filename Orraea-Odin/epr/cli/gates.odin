package main

// The gates that run inside the program, and the raw numbers behind them for the independent check.

import "core:fmt"
import "core:mem"
import "core:strings"
import ep "../src"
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
	return int(u128(ep.mix(r.s, 0)) * u128(below) >> 64)
}

put_oct :: proc(b: ^strings.Builder, x: ep.Octava) {
	fmt.sbprintf(b, "[%d,%d,%d,%d]", x[0], x[1], x[2], x[3])
}

put_real :: proc(b: ^strings.Builder, x: ep.Real) {
	fmt.sbprintf(b, "[%d,%d]", x[0], x[1])
}

put_corr :: proc(b: ^strings.Builder, c: ^ep.Correlation) {
	fmt.sbprintf(b, "{{\"status\":\"%v\",\"sde\":%d,\"t\":[", c.status, c.sde)
	for i in 0..<9 {
		if i > 0 { fmt.sbprint(b, ",") }
		put_real(b, c.t[i / 3][i % 3])
	}
	fmt.sbprint(b, "]}")
}

put_chsh :: proc(b: ^strings.Builder, c: ^ep.Chsh) {
	fmt.sbprintf(b, "{{\"status\":\"%v\",\"shift\":%d,\"settings\":[%d,%d,%d,%d],\"value\":", c.status, c.shift, c.settings[0], c.settings[1], c.settings[2], c.settings[3])
	put_real(b, c.value)
	fmt.sbprint(b, "}")
}

put_mono :: proc(b: ^strings.Builder, m: ^ep.Monogamy_Report) {
	fmt.sbprintf(b, "{{\"status\":\"%v\",\"shift\":%d,\"a\":[%d,%d],\"parts\":[", m.status, m.shift, m.a[0], m.a[1])
	put_real(b, m.largest); fmt.sbprint(b, ",")
	put_real(b, m.s_ab); fmt.sbprint(b, ",")
	put_real(b, m.s_ac)
	fmt.sbprint(b, "]}")
}

put_state :: proc(b: ^strings.Builder, st: ^ep.State) {
	fmt.sbprintf(b, "\"n\":%d,\"sde\":%d,\"amps\":[", st.n, st.sde)
	for i in 0..<1 << uint(st.n) {
		if i > 0 { fmt.sbprint(b, ",") }
		put_oct(b, st.amp[i])
	}
	fmt.sbprint(b, "]")
}

last :: proc(out: ^[dynamic]ep.Epr_Receipt_64) -> ep.Epr_Receipt_64 {
	return out[len(out) - 1]
}

gates_run :: proc(b: ^strings.Builder, receipts: ^[dynamic]ep.Epr_Receipt_64, track: ^mem.Tracking_Allocator, snapshot: string) -> int {
	g := [8]Gate{{id = "EP-G0"}, {id = "EP-G1"}, {id = "EP-G2"}, {id = "EP-G3"}, {id = "EP-G4"}, {id = "EP-G5"}, {id = "EP-G6"}, {id = "EP-G7"}}
	ch := ep.chain_init()
	fmt.sbprintf(b, "{{\n\"package\":\"epr-a001\",\"authority\":\"proposed\",\"decision\":\"HOLD\",\n\"scope\":\"exact classical integer computation; no quantum hardware, no experiment and no speedup claim\",\n")
	g1_werner(b, &g[1], &ch, receipts)
	g2_mermin(b, &g[2], &ch, receipts)
	g3_monogamy(b, &g[3], &ch, receipts)
	circuits(b, &g[3])
	g4_boxes(b, &g[4], &ch, receipts)
	g4_losses(b, &g[4], &ch, receipts)
	g5_swapping(b, &g[5], &ch, receipts)
	g6_guards(b, &g[6], &ch, receipts)
	arithmetic(b, &g[6])
	g7_snapshot(&g[7], receipts[:], snapshot)
	fmt.sbprint(b, "\"receipts\":[")
	for r, i in receipts {
		fmt.sbprintf(b, "%s\n  [%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d]", "," if i > 0 else "", r.result_u64, r.aux_u64, r.value_u_i64, r.value_v_i64,
			r.state_epoch, r.origin_root, r.den_shift_i32, r.ops_u32, u8(r.organ), u8(r.status), r.flags, r.magic)
	}
	fmt.sbprintf(b, "],\n\"seed\":%d,\n", ep.SEED)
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

g1_werner :: proc(b: ^strings.Builder, g: ^Gate, ch: ^ep.Chain, out: ^[dynamic]ep.Epr_Receipt_64) {
	fmt.sbprint(b, "\"directions\":[")
	for d, i in ep.DIRECTION {
		opposite := 0
		for e, j in ep.DIRECTION {
			check(g, i == j || d != e, "a direction is listed twice")
			opposite += int(e[0] == -d[0] && e[1] == -d[1] && e[2] == -d[2])
		}
		check(g, opposite == 1, "a direction without its opposite")
		if i > 0 { fmt.sbprint(b, ",") }
		for x, k in d {
			fmt.sbprint(b, "[" if k == 0 else ",")
			put_real(b, x)
		}
		fmt.sbprint(b, "]")
	}
	fmt.sbprint(b, "],\n\"werner\":[")
	for a in 0..=ep.WERNER_STEPS {
		c, s := ep.werner_correlation(a), ep.werner_chsh(a)
		check(g, s.status == (.OK_NONLOCAL if a >= 46 else .OK_NO_VIOLATION), "the threshold is not between 45 and 46 of 64")
		// S = 2*sqrt(2)*a over 64
		check(g, s.value == {0, i64(a) << uint(s.shift - 5)}, "S is not 2*sqrt(2)*p")
		if a == 0 || a == ep.WERNER_STEPS || abs(a - 45) < 3 {
			append(out, ep.op_werner(ch, a))
			check(g, last(out).status == s.status && last(out).value_v_i64 == s.value[1], "werner receipt")
		}
		fmt.sbprint(b, ",\n  {\"corr\":" if a > 0 else "\n  {\"corr\":")
		put_corr(b, &c)
		fmt.sbprint(b, ",\"chsh\":")
		put_chsh(b, &s)
		fmt.sbprint(b, "}")
	}
	fmt.sbprint(b, "],\n")
}

g2_mermin :: proc(b: ^strings.Builder, g: ^Gate, ch: ^ep.Chain, out: ^[dynamic]ep.Epr_Receipt_64) {
	r := ep.mermin_run()
	check(g, r.status == .OK, "mermin run refused")
	for c, i in r.corr {
		one := i64(1) << uint(r.sde[i])
		check(g, c == {one if i == 0 else -one, 0}, "a GHZ correlation is not exactly +1, -1, -1, -1")
	}
	check(g, r.value == 4, "GHZ must give 4")
	check(g, r.local_max == 2 && r.local_plus2 + r.local_minus2 == 64, "each local strategy gives +2 or -2")
	check(g, r.local_all_four == 0 && r.local_best_hits == 3, "no strategy gives all four answers, the best give three")
	append(out, ep.op_mermin(ch))
	check(g, last(out).status == .OK_NONLOCAL && last(out).value_u_i64 == 4 && last(out).result_u64 == 2 && last(out).aux_u64 == 0, "mermin receipt")
	fmt.sbprint(b, "\"mermin\":{\"corr\":[")
	for c, i in r.corr {
		if i > 0 { fmt.sbprint(b, ",") }
		fmt.sbprintf(b, "[%d,%d,%d]", c[0], c[1], r.sde[i])
	}
	fmt.sbprintf(b, "],\"value\":%d,\"local_max\":%d,\"plus2\":%d,\"minus2\":%d,\"all_four\":%d,\"best_hits\":%d}},\n", r.value, r.local_max, r.local_plus2, r.local_minus2, r.local_all_four, r.local_best_hits)
}

g3_monogamy :: proc(b: ^strings.Builder, g: ^Gate, ch: ^ep.Chain, out: ^[dynamic]ep.Epr_Receipt_64) {
	st: [4]ep.State
	names := [4]string{"singlet_and_spectator", "ghz", "product", "singlet_moved_to_c"}
	_ = ep.prepare_singlet(&st[0], 3)
	_ = ep.prepare_ghz(&st[1])
	_ = ep.state_init(&st[2], 3)
	_ = ep.state_init(&st[3], 3)
	check(g, ep.make_singlet(&st[3], 0, 2) == .OK, "cannot prepare the singlet")
	fmt.sbprint(b, "\"monogamy\":[")
	for &s, i in st {
		m := ep.monogamy_run(&s)
		one := i64(1) << uint(m.shift)
		check(g, m.status == .OK_BOUND_HELD && m.largest == {one << 3, 0}, "each of these four states reaches exactly 8")
		ab, ac := ep.real_mul(m.s_ab, m.s_ab), ep.real_mul(m.s_ac, m.s_ac)
		switch i {
		case 0: check(g, ab == {one << 3, 0} && ac == {}, "singlet: 8 + 0")
		case 1, 2: check(g, ab == {one << 2, 0} && ac == {one << 2, 0}, "GHZ and product: 4 + 4, no Bell violation on either pair")
		case 3: check(g, ab == {} && ac == {one << 3, 0}, "moved singlet: 0 + 8")
		}
		append(out, ep.op_monogamy(ch, &s))
		check(g, last(out).status == .OK_BOUND_HELD && last(out).value_u_i64 == m.largest[0], "monogamy receipt")
		for q in 1..<3 { append(out, ep.op_chsh(ch, &s, 0, q)) }
		fmt.sbprintf(b, "%s\n  {{\"name\":\"%s\",", "," if i > 0 else "", names[i])
		put_state(b, &s)
		fmt.sbprint(b, ",\"mono\":")
		put_mono(b, &m)
		fmt.sbprint(b, "}")
	}
	fmt.sbprint(b, "],\n")
	// With the settings of the design study (all in the xy plane) the GHZ pairs show nothing at all.
	c := ep.correlation(&st[1], 0, 1)
	check(g, c.t[0] == {} && c.t[1] == {} && c.t[2] == {{}, {}, {1 << uint(c.sde), 0}}, "a GHZ pair is correlated in ZZ and nowhere else")
}

// Random circuits: correlations both ways, CHSH, monogamy.
circuits :: proc(b: ^strings.Builder, g: ^Gate) {
	r := Rng{0xE59_0001}
	reached := 0
	fmt.sbprint(b, "\"circuits\":[")
	for c in 0..<150 {
		n := 2 + draw(&r, 3)
		st: ep.State
		first := draw(&r, 1 << uint(n))
		_ = ep.state_init(&st, n, first)
		fmt.sbprintf(b, "%s\n {{\"start\":%d,\"gates\":[", "," if c > 0 else "", first)
		count := 4 + draw(&r, 20)
		for i in 0..<count {
			kind, q := draw(&r, 4), draw(&r, n)
			t := q + 1 + draw(&r, n - 1)
			if t >= n { t -= n }
			e: ep.Status
			switch kind {
			case 0: e = ep.apply_H(&st, q)
			case 1: t = 1 + draw(&r, 7); e = ep.apply_phase(&st, q, t)
			case 2: e = ep.apply_X(&st, q)
			case 3: e = ep.apply_CNOT(&st, q, t)
			}
			check(g, e == .OK, "a gate refused a good state")
			fmt.sbprintf(b, "%s[%d,%d,%d]", "," if i > 0 else "", kind, q, t)
		}
		fmt.sbprint(b, "],")
		put_state(b, &st)
		fmt.sbprint(b, ",\"pairs\":[")
		k := 0
		for q0 in 0..<n {
			for q1 in q0 + 1..<n {
				corr := ep.correlation(&st, q0, q1)
				s := ep.chsh_largest(&corr)
				check(g, corr.status == .OK && (s.status == .OK_NO_VIOLATION || s.status == .OK_NONLOCAL), "a quantum state passed 2*sqrt(2)")
				reached += 1 if s.status == .OK_NONLOCAL else 0
				back := ep.correlation(&st, q1, q0)
				for i in 0..<9 { check(g, corr.t[i / 3][i % 3] == back.t[i % 3][i / 3], "swapping the qubits must transpose the matrix") }
				for step in 0..<4 { // XX, XY, YX, YY by Born's rule
					i, j := step >> 1, step & 1
					turn: [ep.MAX_QUBITS]int
					turn[q0], turn[q1] = i << 1, j << 1
					v, sde, e := ep.born_parity(&st, 1 << uint(q0) | 1 << uint(q1), turn)
					up := uint(max(sde, corr.sde))
					check(g, e == .OK && v[0] << (up - uint(sde)) == corr.t[i][j][0] << (up - uint(corr.sde)) && v[1] << (up - uint(sde)) == corr.t[i][j][1] << (up - uint(corr.sde)), "Born's rule and the operator disagree")
				}
				fmt.sbprintf(b, "%s\n  {{\"q\":[%d,%d],\"corr\":", "," if k > 0 else "", q0, q1)
				put_corr(b, &corr)
				fmt.sbprint(b, ",\"chsh\":")
				put_chsh(b, &s)
				fmt.sbprint(b, "}")
				k += 1
			}
		}
		fmt.sbprint(b, "]")
		if n > 2 {
			m := ep.monogamy_run(&st)
			check(g, m.status == .OK_BOUND_HELD, "monogamy broken")
			fmt.sbprint(b, ",\"mono\":")
			put_mono(b, &m)
		}
		fmt.sbprint(b, "}")
	}
	check(g, reached >= 20, "too few entangled pairs among the random circuits")
	fmt.sbprint(b, "],\n")
}

put_box :: proc(b: ^strings.Builder, box: ^ep.Box, r: ^ep.Box_Report, comma: bool) {
	fmt.sbprint(b, ",\n  [" if comma else "\n  [")
	for i in 0..<16 { fmt.sbprintf(b, "%d,", box[i >> 2][i & 3]) }
	fmt.sbprintf(b, "%d,%d,\"%v\"]", r.largest, r.total, r.status)
}

g4_boxes :: proc(b: ^strings.Builder, g: ^Gate, ch: ^ep.Chain, out: ^[dynamic]ep.Epr_Receipt_64) {
	fmt.sbprint(b, "\"boxes\":[")
	for k in 0..<16 {
		box := ep.local_box(k)
		r := ep.box_judge(&box)
		check(g, r.status == .OK_NO_VIOLATION && r.largest == 2, "a fixed strategy reaches exactly 2")
		put_box(b, &box, &r, k > 0)
	}
	pr := ep.pr_box()
	r := ep.box_judge(&pr)
	check(g, r.status == .OK_ABOVE_QUANTUM && r.largest == 8 && r.total == 2, "the PR box reaches 4 without signaling")
	for row in pr { check(g, row[0] + row[1] == 1 && row[0] + row[2] == 1, "a marginal of the PR box is not one half") }
	append(out, ep.op_box(ch, &pr))
	check(g, last(out).status == .OK_ABOVE_QUANTUM, "PR receipt")
	put_box(b, &pr, &r, true)
	// PR box with white noise: S = 4*w over 100. 50 is local, 70 is still below 2*sqrt(2), 71 is above.
	for w in ([4]i64{50, 51, 70, 71}) {
		mixed: ep.Box
		for i in 0..<16 { mixed[i >> 2][i & 3] = pr[i >> 2][i & 3] * w << 1 + (100 - w) }
		m := ep.box_judge(&mixed)
		check(g, m.status == (.OK_NO_VIOLATION if w == 50 else .OK_ABOVE_QUANTUM if w == 71 else .OK_NONLOCAL), "noisy PR box in the wrong class")
		append(out, ep.op_box(ch, &mixed))
		put_box(b, &mixed, &m, true)
	}
	// Random mixtures of local and relabelled PR boxes never signal; one moved count always does.
	rng := Rng{0xE59_0003}
	seen: [ep.Status]int
	for _ in 0..<200 {
		box: ep.Box
		for _ in 0..<1 + draw(&rng, 4) {
			w := i64(1 + draw(&rng, 1000))
			if draw(&rng, 2) == 0 {
				l := ep.local_box(draw(&rng, 16))
				for k in 0..<16 { box[k >> 2][k & 3] += l[k >> 2][k & 3] * w << 1 }
			} else {
				turn := draw(&rng, 8)
				for k in 0..<16 { box[k >> 2][k & 3] += pr[(k >> 2) ~ (turn & 3)][(k & 3) ~ (turn >> 2)] * w }
			}
		}
		m := ep.box_judge(&box)
		check(g, !ep.refused(m.status), "a box without signaling was refused")
		seen[m.status] += 1
		put_box(b, &box, &m, true)
		from := draw(&rng, 16)
		for box[from >> 2][from & 3] == 0 { from = (from + 1) & 15 }
		box[from >> 2][from & 3] -= 1
		box[from >> 2][(from & 3) ~ (1 + draw(&rng, 3))] += 1
		m = ep.box_judge(&box)
		check(g, m.status == .REFUSED_SIGNALING && m.largest == 0, "signaling was not noticed")
		put_box(b, &box, &m, true)
	}
	check(g, seen[.OK_NO_VIOLATION] > 10 && seen[.OK_NONLOCAL] > 10 && seen[.OK_ABOVE_QUANTUM] > 10, "the random boxes do not cover all classes")
	bad := pr
	bad[0][0], bad[0][1], bad[0][2] = 2, -1, 0
	append(out, ep.op_box(ch, &bad))
	check(g, last(out).status == .REFUSED_INPUT, "a negative count was accepted")
	bad = pr
	bad[3][1] += 1
	append(out, ep.op_box(ch, &bad))
	check(g, last(out).status == .REFUSED_INPUT, "settings with different totals were accepted")
	bad = {}
	append(out, ep.op_box(ch, &bad))
	check(g, last(out).status == .REFUSED_INPUT, "an empty box was accepted")
	fmt.sbprint(b, "],\n")
}

g4_losses :: proc(b: ^strings.Builder, g: ^Gate, ch: ^ep.Chain, out: ^[dynamic]ep.Epr_Receipt_64) {
	model := ep.pearle_mixture()
	r := ep.loss_run(model[:])
	pairs, singles := ep.loss_worst(&r)
	check(g, r.status == .OK && r.s_12 == 48 && r.pairs == {2, 2, 2, 2} && r.single_a == {3, 3} && r.single_b == {3, 3}, "the local model must fake S = 4 with 3 of 4 clicks and 2 of 4 pairs")
	check(g, pairs * 3 == singles * 2, "a click has a partner in 2 of 3 cases")
	append(out, ep.op_loss_model(ch, model[:]))
	check(g, last(out).status == .REFUSED_SELECTION_BIAS && last(out).value_u_i64 == 0, "the fake S = 4 was accepted")
	// All mixtures of one to four of the 81 lossy strategies. None may be taken for nonlocal.
	all: [81]ep.Lossy
	for &s, i in all { s = ep.lossy_strategy(i) }
	all_differ := true
	for i in 1..<81 { for j in 0..<i { all_differ &= all[i] != all[j] } }
	check(g, all_differ && all[0] == {-1, -1, -1, -1} && all[80] == {1, 1, 1, 1}, "the 81 strategies are not all there")
	tried, usable, fakes, accepted, tight := 0, 0, 0, 0, 0
	highest := 0
	pick: [4]int
	for size in 1..=4 {
		pick = {}
		for {
			mixed: [4]ep.Lossy
			for k in 0..<size { mixed[k] = all[pick[k]] }
			tried += 1
			rep := ep.loss_run(mixed[:size])
			if rep.status == .OK {
				usable += 1
				status := ep.loss_judge(&rep)
				highest = max(highest, rep.s_12)
				if abs(rep.s_12) > 24 {
					fakes += 1
					p, s := ep.loss_worst(&rep)
					if (abs(rep.s_12) + 24) * p == 48 * s { tight += 1 }
				}
				if !(status == .OK_NO_VIOLATION && abs(rep.s_12) <= 24) && !(status == .REFUSED_SELECTION_BIAS && abs(rep.s_12) > 24) { accepted += 1 }
			}
			// next choice, never decreasing
			k := size - 1
			for k >= 0 && pick[k] == 80 { k -= 1 }
			if k < 0 { break }
			pick[k] += 1
			for j in k + 1..<size { pick[j] = pick[k] }
		}
	}
	check(g, tried == 81 + 3321 + 91881 + 1929501, "not all mixtures were tried")
	check(g, accepted == 0, "a local model with losses passed for nonlocal")
	check(g, highest == 48 && fakes > 0 && tight > 0, "the bound is never reached, so the test is blunt")
	fmt.sbprintf(b, "\"loss_models\":{{\"tried\":%d,\"usable\":%d,\"above_two\":%d,\"accepted\":%d,\"on_the_bound\":%d,\"highest_times_12\":%d}},\n", tried, usable, fakes, accepted, tight, highest)
	// S = 2*sqrt(2) needs pairs over singles above 2*sqrt(2) - 2 = 0.8284: 828 of 1000 is refused, 829 is not.
	fmt.sbprint(b, "\"loss_verdicts\":[")
	rng := Rng{0xE59_0004}
	near := [4]i64{828, 829, 828427, 828428}
	for i in 0..<300 {
		v: ep.Real
		shift := i32(draw(&rng, 24))
		p, s: i64
		if i < 4 {
			v, shift = {0, 2}, 0
			p, s = near[i], 1000 if i < 2 else 1000000
		} else {
			s = i64(1 + draw(&rng, 1 << uint(1 + draw(&rng, 39))))
			p = i64(1 + draw(&rng, int(s)))
			if i & 1 == 0 { p = s - s >> 3 + s >> 4 }
			one := i64(1) << uint(shift)
			v = {i64(draw(&rng, int(one * 6))) - one * 3, i64(draw(&rng, int(one * 4))) - one * 2}
			if i & 3 == 2 { v = {0, one * 2} }
		}
		status := ep.loss_verdict(v, 1 << uint(shift), p, s)
		if i < 4 { check(g, status == (.REFUSED_SELECTION_BIAS if i & 1 == 0 else .OK_NONLOCAL), "threshold for 2*sqrt(2) is off") }
		check(g, status == ep.loss_verdict(-v, 1 << uint(shift), p, s), "the sign of S must not matter")
		if i < 12 {
			append(out, ep.op_loss(ch, v, shift, p, s))
			check(g, last(out).status == status, "loss receipt")
		}
		fmt.sbprintf(b, "%s\n  [%d,%d,%d,%d,%d,\"%v\"]", "," if i > 0 else "", v[0], v[1], shift, p, s, status)
	}
	fmt.sbprint(b, "],\n")
}

g5_swapping :: proc(b: ^strings.Builder, g: ^Gate, ch: ^ep.Chain, out: ^[dynamic]ep.Epr_Receipt_64) {
	r := ep.swap_run()
	check(g, r.status == .OK, "swapping run refused")
	check(g, ep.correlation_is_zero(&r.before), "A and D are correlated before the measurement")
	check(g, ep.correlation_is_zero(&r.after), "A and D look correlated without the result: that would be a signal")
	for i in 0..<9 {
		sum: ep.Real
		for k in 0..<4 { // all four have the same denominator
			check(g, r.per_result[k].sde == r.per_result[0].sde, "different denominators")
			sum += r.per_result[k].t[i / 3][i % 3]
		}
		check(g, sum == {}, "the four results do not average to nothing")
	}
	fmt.sbprint(b, "\"swapping\":{\"before\":")
	put_corr(b, &r.before)
	fmt.sbprint(b, ",\"after\":")
	put_corr(b, &r.after)
	fmt.sbprint(b, ",\n \"results\":[")
	for k in 0..<4 {
		s := r.chsh[k]
		check(g, s.status == .OK_NONLOCAL && s.value == {0, 2 << uint(s.shift)}, "a result without S = 2*sqrt(2)")
		for j in 0..<k { check(g, r.per_result[j].t != r.per_result[k].t, "two results give the same state") }
		append(out, ep.op_swap(ch, k))
		check(g, last(out).status == .OK_NONLOCAL && last(out).value_v_i64 == s.value[1], "swap receipt")
		fmt.sbprint(b, ",\n  {\"corr\":" if k > 0 else "\n  {\"corr\":")
		put_corr(b, &r.per_result[k])
		fmt.sbprint(b, ",\"chsh\":")
		put_chsh(b, &s)
		fmt.sbprint(b, "}")
	}
	append(out, ep.op_swap(ch, 4))
	check(g, last(out).status == .REFUSED_OVERFLOW, "a fifth result was accepted")
	fmt.sbprint(b, "]},\n")
}

g6_guards :: proc(b: ^strings.Builder, g: ^Gate, ch: ^ep.Chain, out: ^[dynamic]ep.Epr_Receipt_64) {
	st: ep.State
	_ = ep.swap_prepare(&st)
	_ = ep.apply_phase(&st, 0, 1)
	_ = ep.apply_H(&st, 0)
	for sde in ([4]i32{62, 63, -1, max(i32)}) {
		x := st
		x.sde = sde
		append(out, ep.op_chsh(ch, &x, 0, 1))
		check(g, last(out).status == .REFUSED_OVERFLOW, "exponent out of range accepted")
	}
	for big in ([3]i64{ep.SAFE_M_I128 + 1, -ep.SAFE_M_I128 - 1, min(i64)}) {
		x := st
		x.amp[5][2] = big
		append(out, ep.op_chsh(ch, &x, 0, 1))
		check(g, last(out).status == .REFUSED_OVERFLOW, "coefficient out of range accepted")
		kept := x
		check(g, ep.apply_H(&x, 0) == .REFUSED_OVERFLOW && x == kept, "a gate took a coefficient out of range")
	}
	caught := 0
	for i in 0..<16 {
		for k in 0..<4 {
			for d in ([2]i64{1, -1}) {
				x := st
				x.amp[i][k] += d
				c := ep.correlation(&x, 0, 1)
				caught += int(c.status == .REFUSED_NON_UNITARY && c.t == {})
			}
		}
	}
	check(g, caught == 128, "a changed coefficient was accepted")
	// |1 + zeta|^2 = 2 + sqrt(2): the whole-number part alone looks like a good state of exponent 1.
	odd := ep.State{n = 2, sde = 1}
	odd.amp[0] = {1, 1, 0, 0}
	check(g, ep.check_state_admissible(&odd) == .REFUSED_NON_UNITARY, "the norm check overlooks the sqrt(2) part")
	// Exact at the largest exponent, one more H is refused and changes nothing.
	top := ep.State{n = 2, sde = 61}
	top.amp[0], top.amp[1] = {1 << 30, 0, 0, 0}, {1 << 30, 0, 0, 0}
	check(g, ep.check_state_admissible(&top) == .OK, "exponent 61 must be accepted")
	append(out, ep.op_chsh(ch, &top, 0, 1))
	check(g, last(out).status == .REFUSED_OVERFLOW, "correlations stop at exponent 24")
	top.amp[0][0] += 1
	kept := top
	check(g, ep.apply_H(&top, 0) == .REFUSED_OVERFLOW && top == kept, "a refused H changed the state")
	// Exponent 24 is accepted and 25 is not. The state is |00> and not reduced on purpose.
	edge := ep.State{n = 2, sde = 24}
	edge.amp[0] = {1 << 12, 0, 0, 0}
	c := ep.correlation(&edge, 0, 1)
	check(g, c.status == .OK && c.t[2][2] == {1 << 24, 0}, "exponent 24 must work")
	edge.sde = 26
	edge.amp[0] = {1 << 13, 0, 0, 0}
	c = ep.correlation(&edge, 0, 1)
	check(g, c.status == .REFUSED_OVERFLOW, "exponent 26 must be refused")
	c = ep.correlation(&edge, 0, 1)
	check(g, ep.chsh_largest(&c).status == .REFUSED_OVERFLOW, "a refused correlation led to a CHSH value")
	// No operation makes numbers this large, so the guard of the receipt is called directly.
	spare := ep.chain_init()
	for v in ([4][2]i128{{1 << 63, 0}, {0, 1 << 63}, {0, 1 << 64}, {-(1 << 63) - 1, 0}}) {
		big := ep.emit(&spare, .WERNER, .OK_NONLOCAL, 1, 1, v[0], v[1], 0, 0)
		check(g, big.status == .REFUSED_OVERFLOW && big.value_u_i64 == 0 && big.value_v_i64 == 0 && big.result_u64 == 0, "a value was cut to 64 bits")
	}
	// Arguments
	for q in ([4][2]int{{0, 0}, {0, 4}, {-1, 1}, {4, 0}}) {
		append(out, ep.op_chsh(ch, &st, q[0], q[1]))
		check(g, last(out).status == .REFUSED_OVERFLOW, "bad pair of qubits accepted")
	}
	y := st
	check(g, ep.apply_CNOT(&y, 2, 2) == .REFUSED_NON_UNITARY && ep.apply_H(&y, 4) == .REFUSED_OVERFLOW && ep.apply_X(&y, -1) == .REFUSED_OVERFLOW && ep.apply_CNOT(&y, 4, 0) == .REFUSED_OVERFLOW && ep.apply_CNOT(&y, 0, 4) == .REFUSED_OVERFLOW && ep.apply_phase(&y, 9, 1) == .REFUSED_OVERFLOW, "bad gate argument accepted")
	check(g, y == st, "a refused gate changed the state")
	check(g, ep.state_init(&y, 5) == .REFUSED_OVERFLOW && ep.state_init(&y, 2, 4) == .REFUSED_OVERFLOW && ep.prepare_singlet(&y, 1) == .REFUSED_OVERFLOW, "bad size accepted")
	for a in ([2]int{-1, 65}) {
		append(out, ep.op_werner(ch, a))
		check(g, last(out).status == .REFUSED_INPUT, "visibility outside 0 to 1 accepted")
	}
	two: ep.State
	_ = ep.prepare_singlet(&two, 2)
	append(out, ep.op_monogamy(ch, &two))
	check(g, last(out).status == .REFUSED_OVERFLOW, "monogamy with two qubits accepted")
	_, _, e := ep.born_parity(&two, 0, {})
	_, _, e2 := ep.born_parity(&two, 4, {})
	check(g, e == .REFUSED_OVERFLOW && e2 == .REFUSED_OVERFLOW, "bad mask accepted")
	ad: ep.State
	_ = ep.state_init(&y, 4)
	check(g, ep.swap_given(&y, 0, &ad) == .REFUSED_NON_UNITARY, "a result of chance 1 was scaled as if it were one quarter")
	// Values that belong to no experiment
	check(g, ep.loss_verdict({5, 0}, 1, 1, 1) == .REFUSED_INPUT && ep.loss_verdict({4, 0}, 1, 1, 1) == .OK_ABOVE_QUANTUM && ep.loss_verdict({3, 0}, 0, 1, 1) == .REFUSED_OVERFLOW && ep.loss_verdict({3, 0}, 1, 0, 1) == .REFUSED_INPUT && ep.loss_verdict({3, 0}, 1, 2, 1) == .REFUSED_INPUT, "impossible loss figures accepted")
	append(out, ep.op_loss(ch, {3, 0}, 41, 1, 1))
	check(g, last(out).status == .REFUSED_OVERFLOW, "denominator out of range accepted")
	append(out, ep.op_loss_model(ch, nil))
	check(g, last(out).status == .REFUSED_INPUT, "an empty model was accepted")
	fmt.sbprintf(b, "\"guards\":{{\"single_changes_tried\":128,\"caught\":%d}},\n", caught)
}

// Comparator and ring products on values up to the stated limits, for the Python check.
arithmetic :: proc(b: ^strings.Builder, g: ^Gate) {
	r := Rng{0xE59_0002}
	fmt.sbprint(b, "\"comparisons\":[")
	pu, pv := i64(1), i64(1) // best approximations of sqrt(2): pu over pv, the hardest cases
	for i in 0..<400 {
		c: [4]i64
		if i < 80 {
			if i & 1 == 0 && i > 0 && pu < 1 << 61 { pu, pv = pu + pv << 1, pu + pv }
			c = {pu, 0, 0, pv} if i & 1 == 0 else {0, pv, pu, 0}
		} else {
			lim := uint(4 + draw(&r, 60))
			for &x in c { x = i64(ep.mix(r.s, u64(draw(&r, 1 << 30)))) >> (64 - lim) }
			if i & 7 == 0 { c[2], c[3] = c[0], c[1] }
		}
		s, ok := ep.cmp_zsqrt2(c[0], c[1], c[2], c[3])
		back, ok2 := ep.cmp_zsqrt2(c[2], c[3], c[0], c[1])
		check(g, ok == ok2 && s == -back, "comparison is not antisymmetric")
		fmt.sbprintf(b, "%s\n  [%d,%d,%d,%d,%d,%v]", "," if i > 0 else "", c[0], c[1], c[2], c[3], s, ok)
	}
	fmt.sbprint(b, "],\n\"wide_signs\":[")
	hu, hv := i128(1), i128(1)
	for i in 0..<240 {
		u, v: i128
		if i < 160 {
			if i & 1 == 0 && i > 0 && hu < 1 << 124 { hu, hv = hu + hv << 1, hu + hv }
			u, v = hu, -hv
			if i & 1 != 0 { u, v = -hu, hv }
		} else {
			lim := uint(2 + draw(&r, 124))
			u = i128(u128(ep.mix(r.s, 1)) << 64 | u128(ep.mix(r.s, 2))) >> (128 - lim)
			v = i128(u128(ep.mix(r.s, 3)) << 64 | u128(ep.mix(r.s, 4))) >> (128 - lim)
		}
		neg := ep.negative_wide(u, v)
		check(g, u == 0 && v == 0 || neg != ep.negative_wide(-u, -v), "wide sign is not odd")
		fmt.sbprintf(b, "%s\n  [%d,%d,%v]", "," if i > 0 else "", u, v, neg)
	}
	fmt.sbprint(b, "],\n\"products\":[")
	for i in 0..<200 {
		x, y: ep.Octava
		for k in 0..<4 {
			lim := ep.SAFE_M_I128 if i < 100 else 9
			x[k] = i64(draw(&r, int(lim) * 2 + 1)) - lim
			y[k] = i64(draw(&r, int(lim) * 2 + 1)) - lim
			if i < 16 { x[k], y[k] = lim if i >> uint(k) & 1 == 0 else -lim, lim }
		}
		p, s := ep.oct_mul(x, y), ep.oct_mul_sqrt2(x)
		u, v := ep.oct_norm_sq(x)
		check(g, ep.oct_is_div_sqrt2(s) && ep.oct_div_sqrt2(s) == x, "division does not undo the product with sqrt(2)")
		check(g, ep.oct_mul_z(ep.oct_mul_z(ep.oct_mul_z(ep.oct_mul_z(x)))) == -x, "zeta^4 is not -1")
		fmt.sbprintf(b, "%s\n  [", "," if i > 0 else "")
		for o, k in ([5]ep.Octava{x, y, p, s, ep.oct_conj(x)}) {
			if k > 0 { fmt.sbprint(b, ",") }
			put_oct(b, o)
		}
		fmt.sbprintf(b, ",[%d,%d],%v]", u, v, ep.oct_is_div_sqrt2(x))
	}
	fmt.sbprint(b, "],\n")
}

g7_snapshot :: proc(g: ^Gate, receipts: []ep.Epr_Receipt_64, path: string) {
	check(g, cold.save(path, ep.SEED, receipts), "cannot save the snapshot")
	back := make([]ep.Epr_Receipt_64, len(receipts))
	defer delete(back)
	n, v := cold.load(path, ep.SEED, back)
	check(g, v == .OK && n == len(receipts), "the snapshot does not load")
	same := true
	for r, i in receipts { same &= r == back[i] }
	check(g, same, "a reloaded receipt differs")
	_, other := cold.load(path, ep.SEED + 1)
	check(g, other == .HEADER, "a foreign seed was accepted")
}

g0_memory :: proc(b: ^strings.Builder, g: ^Gate, track: ^mem.Tracking_Allocator) {
	check(g, size_of(ep.Epr_Receipt_64) == 64 && align_of(ep.Epr_Receipt_64) == 64, "receipt layout")
	ghz: ep.State
	_ = ep.prepare_ghz(&ghz)
	pr := ep.pr_box()
	model := ep.pearle_mixture()
	ch := ep.chain_init()
	x: u64
	context.temp_allocator = context.allocator // a hidden temporary would count too
	before := track.total_allocation_count
	for i in 0..<10_000 {
		r: ep.Epr_Receipt_64
		switch i & 7 {
		case 0: r = ep.op_werner(&ch, i >> 3 & 63)
		case 1: r = ep.op_mermin(&ch)
		case 2: r = ep.op_monogamy(&ch, &ghz)
		case 3: r = ep.op_chsh(&ch, &ghz, 0, 1)
		case 4: r = ep.op_box(&ch, &pr)
		case 5: r = ep.op_loss(&ch, {0, 2}, 0, 9, 10)
		case 6: r = ep.op_swap(&ch, i >> 3 & 3)
		case 7: r = ep.op_loss_model(&ch, model[:])
		}
		check(g, ep.refused(r.status) == (i & 7 == 7), "a hot call gave the wrong answer")
		x ~= r.origin_root
	}
	allocs := track.total_allocation_count - before
	check(g, allocs == 0, "a hot call allocated")
	check(g, len(track.allocation_map) == 0, "memory leaked")
	check(g, len(track.bad_free_array) == 0, "bad free")
	check(g, track.total_allocation_count > 0, "the tracking allocator saw nothing at all")
	fmt.sbprintf(b, "\"memory\":{{\"receipt_bytes\":%d,\"hot_calls\":10000,\"hot_allocations\":%d,\"leaks\":%d,\"bad_frees\":%d,\"hot_chain\":%d}},\n",
		size_of(ep.Epr_Receipt_64), allocs, len(track.allocation_map), len(track.bad_free_array), x)
}
