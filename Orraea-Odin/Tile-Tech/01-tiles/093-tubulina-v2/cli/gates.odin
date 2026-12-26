package main

// The gates that run inside the program, and the raw numbers behind them for the independent check.

import "core:fmt"
import "core:mem"
import "core:math/bits"
import "core:strings"
import tb "../../tubulina/src"
import cold "../../tubulina/cold"
import tb2 "../src"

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

Run :: struct {
	b:   ^strings.Builder,
	ch:  tb.Chain,
	out: ^[dynamic]tb.Tubulin_Receipt_64,
}

keep :: proc(r: ^Run, x: tb.Tubulin_Receipt_64) -> tb.Tubulin_Receipt_64 {
	append(r.out, x)
	return x
}

gates_run :: proc(b: ^strings.Builder, receipts: ^[dynamic]tb.Tubulin_Receipt_64, track: ^mem.Tracking_Allocator, snapshot: string) -> int {
	g := [8]Gate{{id = "V2-G0"}, {id = "V2-G1"}, {id = "V2-G2"}, {id = "V2-G3"}, {id = "V2-G4"}, {id = "V2-G5"}, {id = "V2-G6"}, {id = "V2-G7"}}
	r := Run{b, tb.chain_init(tb2.SEED), receipts}
	fmt.sbprintf(b, "{{\n\"package\":\"tubulina-v2-a001\",\"authority\":\"proposed\",\"decision\":\"HOLD\",\n\"scope\":\"classical whole-number computation and models of published formulas; no claim about consciousness, biology or quantum hardware\",\n")
	g1_rule(&r, &g[1])
	g1_repair(&r, &g[1])
	g2_islands(&r, &g[2])
	g3_traffic(&r, &g[3])
	g4_walk(&r, &g[4])
	g4_routes(&r, &g[4])
	g5_models(&r, &g[5])
	g6_seam(&r, &g[6])
	g7_guards(&r, &g[7])
	g7_snapshot(&g[7], receipts[:], snapshot)
	fmt.sbprint(b, "\"receipts\":[")
	for x, i in receipts {
		fmt.sbprintf(b, "%s\n  [%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d]", "," if i > 0 else "", x.result_u64, x.aux_u64, x.metric_num_i64, x.metric_den_i64,
			x.state_epoch, x.origin_root, x.tip_len_u8, x.gtp_cap_u8, x.active_motors_u8, u8(x.organ), u8(x.status), x.version_u8, x.flags_u16, x.ops_u32, x.magic)
	}
	fmt.sbprintf(b, "],\n\"seed\":%d,\n", tb2.SEED)
	g0_memory(b, &g[0], track)
	fmt.sbprint(b, "\"gates\":[")
	bad := 0
	for x, i in g {
		verdict := "PASS" if x.failed == 0 else "FAIL"
		fmt.sbprintf(b, "%s\n  {{\"gate\":\"%s\",\"in_program\":\"%s\",\"checks\":%d,\"failed\":%d,\"first_failure\":\"%s\"}}", "," if i > 0 else "", x.id, verdict, x.checks, x.failed, x.first)
		fmt.printfln("%s %s %d checks, %d failed %s", x.id, verdict, x.checks, x.failed, x.first)
		bad += x.failed
	}
	fmt.sbprint(b, "]\n}\n")
	return bad
}

g1_rule :: proc(r: ^Run, g: ^Gate) {
	s := u64(0x7B2_0001)
	sum: [2]int
	low := [2]int{832, 832}
	wins := 0
	for i in 0..<1000 {
		start: tb.Lattice
		fill(&start, &s)
		if i < 100 {
			a, b, c, d := start, start, start, start
			tb.ca_run(&a, 5)
			tb2.rule_run(&b, tb2.RULE_A001, 5)
			check(g, a == b, "the table of the a001 rule is wrong")
			tb2.rule_run(&c, tb2.RULE_BEST, 5)
			tb2.best_rule_run(&d, 5)
			check(g, c == d, "the written-out rule differs from its table")
			tb2.best_rule_run(&d, -5)
			tb2.rule_run(&b, tb2.RULE_A001, -5)
			check(g, d == start && b == start, "a rule does not run back")
		}
		p, z := draw(&s, 13), draw(&s, 64)
		n: [2]int
		n[0] = tb.defect_spread(&start, p, z, 16)
		x, y := start, start
		y[p] ~= 1 << uint(z)
		tb2.best_rule_run(&x, 16)
		tb2.best_rule_run(&y, 16)
		n[1] = tb.lattice_distance(&x, &y)
		for k in 0..<2 { sum[k] += n[k]; low[k] = min(low[k], n[k]) }
		wins += int(n[1] > n[0])
	}
	check(g, sum[1] > sum[0] && wins > 900, "the best rule must spread defects further on new states")
	fmt.sbprintf(r.b, "\"spread_16\":{{\"states\":1000,\"sum_a001\":%d,\"sum_best\":%d,\"lowest_a001\":%d,\"lowest_best\":%d,\"best_wins\":%d}},\n", sum[0], sum[1], low[0], low[1], wins)
}

// Runs `ticks` with notes. flips[i] happens right after flips[i].tick ticks. good is the run without flips.
damaged_run :: proc(start: tb.Lattice, ticks: int, flips: []tb2.Flip) -> (g: tb2.Log, l, good: tb.Lattice) {
	l, good = start, start
	g = tb2.log_init(&l)
	for t in 0..=ticks {
		for f in flips { if int(f.tick) == t { l[f.p] ~= 1 << f.z } }
		if t < ticks { _ = tb2.log_step(&g, &l) }
	}
	tb2.best_rule_run(&good, ticks)
	return g, l, good
}

g1_repair :: proc(r: ^Run, g: ^Gate) {
	s := u64(0x7B2_0002)
	start: tb.Lattice
	fill(&start, &s)
	single := 0
	for cell in 0..<832 {
		for t in ([4]u16{0, 1, 33, 64}) {
			f := tb2.Flip{t, u8(cell >> 6), u8(cell & 63)}
			n, l, good := damaged_run(start, 64, {f})
			x := tb2.log_repair(&n, &l)
			single += int(x.ok && x.count == 1 && x.flip[0] == f && l == good)
		}
	}
	check(g, single == 832 * 4, "a single flip was not found and undone")
	several, flips := 0, 0
	for _ in 0..<500 {
		fill(&start, &s)
		list: [16]tb2.Flip
		count := 2 + draw(&s, 15)
		for i in 0..<count { list[i] = {u16(16 * (count - 1 - i) + draw(&s, 16)), u8(draw(&s, 13)), u8(draw(&s, 64))} }
		n, l, good := damaged_run(start, 256, list[:count])
		x := tb2.log_repair(&n, &l)
		several += int(x.ok && x.count == count && x.flip == list && l == good)
		flips += count
	}
	check(g, several == 500, "several flips at different ticks were not all undone")
	// Two or three at once are too many. They must be refused, not repaired wrongly.
	refused: [2]int
	for k in 0..<2 {
		for _ in 0..<1000 {
			fill(&start, &s)
			t := u16(draw(&s, 65))
			list: [3]tb2.Flip
			for i in 0..<2 + k {
				again := true
				for again {
					list[i] = {t, u8(draw(&s, 13)), u8(draw(&s, 64))}
					again = false
					for f in list[:i] { again |= f == list[i] }
				}
			}
			n, l, _ := damaged_run(start, 64, list[:2 + k])
			was := l
			refused[k] += int(!tb2.log_repair(&n, &l).ok && l == was)
		}
	}
	check(g, refused == {1000, 1000}, "two or three flips at once were not refused")
	list := [2]tb2.Flip{{40, 12, 63}, {3, 0, 0}}
	n, l, _ := damaged_run(random_lattice(0x7B2), 64, list[:])
	put_words(r.b, "repair_start", random_lattice(0x7B2))
	put_words(r.b, "repair_damaged", l)
	x := keep(r, tb2.op_repair(&r.ch, &n, &l))
	check(g, x.status == .OK_RESCUED && x.metric_num_i64 == 2 && x.aux_u64 == 40 << 16 | 12 << 8 | 63, "repair receipt")
	put_words(r.b, "repair_healed", l)
	fmt.sbprintf(r.b, "\"repair_notes\":[")
	for v, i in n.note[:65] { fmt.sbprintf(r.b, "%s%d", "," if i > 0 else "", v) }
	fmt.sbprintf(r.b, "],\n\"repair\":{{\"single_tried\":3328,\"single_repaired\":%d,\"several_tried\":500,\"several_repaired\":%d,\"flips_in_several\":%d,\"double_refused\":%d,\"triple_refused\":%d}},\n", single, several, flips, refused[0], refused[1])
}

put_words :: proc(b: ^strings.Builder, name: string, l: tb.Lattice) {
	fmt.sbprintf(b, "\"%s\":[", name)
	for w, i in l { fmt.sbprintf(b, "%s%d", "," if i > 0 else "", w) }
	fmt.sbprint(b, "],\n")
}

// Every way to lay five islands on the even heights 4 to 42: 15,504 layouts, storms of 1 to 50 ticks.
g2_islands :: proc(r: ^Run, g: ^Gate) {
	EVENLY :: u64(1 << 8 | 1 << 16 | 1 << 24 | 1 << 32 | 1 << 40)
	STORM :: 50
	even := tb2.storm_score(EVENLY, STORM)
	none := tb2.storm_score(0, STORM)
	best, best_score, layouts, better := u64(0), 0, 0, 0
	for set := u64(31); set < 1 << 20; {
		islands := u64(0)
		for k in 0..<uint(20) { if set >> k & 1 != 0 { islands |= 1 << (4 + 2 * k) } }
		score := tb2.storm_score(islands, STORM)
		layouts += 1
		better += int(score > even)
		if score > best_score { best, best_score = islands, score }
		low := set & -set // next larger number with five set bits
		up := set + low
		set = up | ((set ~ up) >> 2) >> uint(bits.count_trailing_zeros(low))
	}
	check(g, layouts == 15_504 && best_score > even && even > none, "layouts of islands")
	fmt.sbprintf(r.b, "\"islands\":{{\"layouts\":%d,\"storms\":%d,\"score_none\":%d,\"score_every_8\":%d,\"score_best\":%d,\"best\":%d,\"better_than_every_8\":%d}},\n", layouts, STORM, none, even, best_score, best, better)
}

g3_traffic :: proc(r: ^Run, g: ^Gate) {
	s := u64(3) << 32 // the trial used 1 << 32 and 2 << 32
	CHECKED :: 150
	POLICIES :: [3]tb2.Policy{tb2.POLICY_A001, {1, 1}, tb2.POLICY_BEST}
	total: [3]struct { waiting, stuck, ticks, delivered: int }
	first := total // sums over the tracks that the Python check drives again
	motors := 0
	for i in 0..<1000 {
		start := rush(&s)
		motors += start.count
		if i == CHECKED { first = total }
		for policy, k in POLICIES {
			t := start
			c := &total[k]
			for t.tick < 400 && tb.track_tally(&t).active > 0 {
				moves := t.moves
				tb2.traffic_step(&t, policy)
				n := tb.track_tally(&t)
				hits, torn := tb.track_audit(&t)
				check(g, hits == 0 && !torn && n.active + n.delivered == t.count && n.detached == 0, "traffic broke a rule")
				c.waiting += n.active - (t.moves - moves)
				c.ticks += n.active
			}
			c.stuck += tb.track_tally(&t).active
			c.delivered += tb.track_tally(&t).delivered
			for m in t.motor[:t.count] { check(g, m.kind == .KINESIN || m.state == .ACTIVE || m.z == 0, "a Dynein unloaded above the soma") }
			if i < 3 {
				u := start
				x := keep(r, tb2.op_traffic(&r.ch, &u, policy))
				check(g, u == t && int(x.result_u64 & 0xFFFF) == tb.track_tally(&t).delivered, "traffic receipt")
			}
		}
	}
	check(g, total[2].stuck == 0 && total[2].delivered == motors, "the best policy must bring every motor home")
	check(g, total[2].waiting * 10 < total[0].waiting && total[2].ticks < total[0].ticks, "the best policy must save waiting")
	fmt.sbprintf(r.b, "\"traffic\":{{\"tracks\":1000,\"motors\":%d,\"rows_look_kinesin_look_dynein_waiting_stuck_ticks\":[", motors)
	for policy, k in POLICIES { fmt.sbprintf(r.b, "%s[%d,%d,%d,%d,%d]", "," if k > 0 else "", policy.kinesin_look, policy.dynein_look, total[k].waiting, total[k].stuck, total[k].ticks) }
	fmt.sbprintf(r.b, "],\"checked_first\":%d,\"sums_of_first\":[", CHECKED)
	for c, k in first { fmt.sbprintf(r.b, "%s[%d,%d,%d]", "," if k > 0 else "", c.waiting, c.stuck, c.ticks) }
	fmt.sbprint(r.b, "]},\n")
}

g4_walk :: proc(r: ^Run, g: ^Gate) {
	a, b := tb.ring_even(6), tb.ring_even(6)
	for tb.ring13_walk_step_checked(&a, 1) == .OK_EXACT {
		check(g, tb2.long_step(&b, 1) == .OK_EXACT && a == b, "the long walk must equal that of a001 where both work")
	}
	fmt.sbprint(r.b, "\"long_walks\":[")
	for seam in 0..<4 {
		w := tb.ring_even(6)
		start := w
		steps := 0
		for tb2.long_step(&w, seam) == .OK_EXACT {
			steps += 1
			check(g, tb2.long_check(&w) == .OK_EXACT, "the long walk lost its norm")
		}
		kept := w
		check(g, steps == 123 + seam & 1 && tb2.long_step(&w, seam) == .REFUSED_OVERFLOW && w == kept, "the long walk must do 123 or 124 steps and then refuse cleanly")
		fmt.sbprintf(r.b, "%s\n {{\"seam\":%d,\"steps\":%d,\"sde\":%d,\"largest\":%d,\"amps\":[", "," if seam > 0 else "", seam, steps, w.sde, tb.ring_max_coeff(&w))
		for x, i in w.amp { fmt.sbprintf(r.b, "%s[%d,%d,%d,%d]", "," if i > 0 else "", x[0], x[1], x[2], x[3]) }
		fmt.sbprint(r.b, "]}")
		for _ in 0..<steps { check(g, tb2.long_unstep(&w, seam) == .OK_EXACT, "a long step back was refused") }
		check(g, w == start, "the long walk must run back bit for bit")
		x := keep(r, tb2.op_long_walk(&r.ch, &w, seam, 120))
		check(g, x.status == .OK_EXACT && x.aux_u64 == 120, "long walk receipt")
	}
	fmt.sbprint(r.b, "],\n\"signs\":[")
	s := u64(0x7B2_0004)
	pu, pv := i128(1), i128(1) // best approximations of sqrt(2), the hardest cases
	for i in 0..<300 {
		u, v: i128
		if i < 160 {
			if pu < 1 << 124 { pu, pv = pu + pv * 2, pu + pv }
			u, v = pu, -pv
			if i & 1 == 1 { u, v = -u - i128(i & 2), -v }
		} else {
			u = i128(u128(next(&s)) << 64 | u128(next(&s))) >> uint(draw(&s, 127))
			v = i128(u128(next(&s)) << 64 | u128(next(&s))) >> uint(draw(&s, 127))
			if i & 15 == 0 { u = 0 }
			if i & 15 == 1 { v = 0 }
		}
		sign := tb2.sign_zsqrt2(u, v)
		check(g, tb2.sign_zsqrt2(-u, -v) == -sign, "the sign is not antisymmetric")
		fmt.sbprintf(r.b, "%s\n  [%d,%d,%d]", "," if i > 0 else "", u, v, sign)
	}
	fmt.sbprint(r.b, "],\n")
}

g4_routes :: proc(r: ^Run, g: ^Gate) {
	fmt.sbprint(r.b, "\"routes\":[")
	for seam in 0..<8 {
		check(g, tb2.ports_after_lap(seam, 0) == tb.seam_switch(seam), "the plain readout must equal that of a001")
		check(g, tb2.ports_after_lap(seam, 0, true) == tb.seam_switch_decohered(seam), "so must the one with a lost phase")
		for lost in ([2]bool{false, true}) {
			x := keep(r, tb2.op_route(&r.ch, seam, lost))
			want := tb2.Route.NONE_DECOHERED if lost else tb2.Route(1 + seam & 3)
			z := u64(48) if lost else u64(tb2.WALL_OF[want]) - 1
			check(g, x.result_u64 == u64(want) && x.aux_u64 == z && x.status == (.OK_DECOHERED if lost else .OK_DELIVERED), "route or height of delivery")
			fmt.sbprintf(r.b, "%s[%d,%d,%d,%d]", "" if seam == 0 && !lost else ",", seam, int(lost), x.result_u64, x.aux_u64)
		}
	}
	fmt.sbprint(r.b, "],\n")
}

g5_models :: proc(r: ^Run, g: ^Gate) {
	x, raw, voted := tb2.op_recall(&r.ch, 10_000, 0x7B2_0005)
	_ = keep(r, x)
	any3, any4 := int(x.result_u64), int(x.aux_u64)
	check(g, any3 > voted && any4 >= any3 && voted > raw, "order of the readouts")
	check(g, abs(any3 - 9899) <= 30, "recall from any of three copies is off its expected value")
	fmt.sbprintf(r.b, "\"recall\":{{\"trials\":10000,\"raw\":%d,\"voted\":%d,\"any_of_3\":%d,\"any_of_4\":%d}},\n\"bit_errors\":[", raw, voted, any3, any4)
	for gain in i64(0)..=15 {
		any, vote := tb2.bit_error_3(15, gain, true), tb2.bit_error_3(15, gain, false)
		check(g, (any < vote) == (gain < 2), "any copy must beat the vote below 2 percent of false bits, and lose from there on")
		fmt.sbprintf(r.b, "%s[%d,%d,%d]", "," if gain > 0 else "", gain, any, vote)
	}
	fmt.sbprint(r.b, "],\n\"condensate\":[")
	before := i64(0)
	for pump, i in ([10]i64{0, 1, 2, 4, 6, 8, 12, 16, 32, 64}) {
		x = keep(r, tb2.op_condensate(&r.ch, pump, 120))
		share := (20_000 * x.metric_num_i64 + x.metric_den_i64) / (2 * x.metric_den_i64)
		check(g, i < 2 || share >= before, "more pumping must not lower the share")
		before = share
		e := tb2.condensate_fine(pump, 120)
		fmt.sbprintf(r.b, "%s[%d,%d", "," if i > 0 else "", pump, share)
		for v in e { fmt.sbprintf(r.b, ",%d", v) }
		fmt.sbprint(r.b, "]")
	}
	fmt.sbprint(r.b, "],\n")
}

g6_seam :: proc(r: ^Run, g: ^Gate) {
	s := u64(0x7B2_0006)
	zero_det, other_det := 0, 0
	fmt.sbprint(r.b, "\"seam_modes\":[")
	for i in 0..<1000 {
		b: [12]i64
		for &x, k in b { x = i64(1 + draw(&s, 9)) * (1 if next(&s) >> 63 == 0 else -1); if i == 0 { x = 2 - i64(k & 1) } }
		seam := i64(1 + draw(&s, 9)) if i > 0 else 1
		psi := tb2.seam_mode(&b, seam)
		ring := tb2.ring_with(&b, {0, -seam})
		check(g, psi != {} && tb.ssh_apply(&ring, &psi) == {}, "not a zero mode")
		if i == 0 { check(g, psi == tb.PSI_SEAM, "the bonds of a001 must give the mode of a001") }
		zero_det += int(tb.ssh_det(&ring) == {})
		ring = tb2.ring_with(&b, {i64(1 + draw(&s, 3)), -seam}) // the same ring, no longer a quarter turn
		other_det += int(tb.ssh_det(&ring) != {})
		if i < 20 {
			_ = keep(r, tb2.op_seam_mode(&r.ch, &b, seam))
			fmt.sbprintf(r.b, "%s\n {{\"bonds\":[", "," if i > 0 else "")
			for x, k in b { fmt.sbprintf(r.b, "%s%d", "," if k > 0 else "", x) }
			fmt.sbprintf(r.b, "],\"seam\":%d,\"mode\":[", seam)
			for x, k in psi { fmt.sbprintf(r.b, "%s[%d,%d]", "," if k > 0 else "", x[0], x[1]) }
			fmt.sbprint(r.b, "]}")
		}
	}
	check(g, zero_det == 1000 && other_det == 1000, "the zero mode must hang on the quarter turn, not on the bonds")
	fmt.sbprintf(r.b, "],\n\"seam_counts\":{{\"rings\":1000,\"zero_with_quarter_turn\":%d,\"gapped_with_other_phase\":%d}},\n", zero_det, other_det)
}

g7_guards :: proc(r: ^Run, g: ^Gate) {
	refuse :: proc(r: ^Run, g: ^Gate, x: tb.Tubulin_Receipt_64, want: tb.Status) {
		y := keep(r, x)
		check(g, y.status == want && y.result_u64 == 0 && y.metric_num_i64 == 0, "bad input accepted, or a refusal with a result")
	}
	start := random_lattice(5)
	n, l, _ := damaged_run(start, 256, nil)
	was := l
	check(g, !tb2.log_step(&n, &l) && l == was && n.ticks == 256, "a full log took another tick")
	bad := n
	bad.start ~= 1
	refuse(r, g, tb2.op_repair(&r.ch, &bad, &l), .REFUSED_OVERFLOW)
	bad = n
	bad.ticks = 257
	refuse(r, g, tb2.op_repair(&r.ch, &bad, &l), .REFUSED_OVERFLOW)
	check(g, l == was, "a refused repair changed the lattice")
	t: tb.Track
	refuse(r, g, tb2.op_traffic(&r.ch, &t, tb2.POLICY_BEST), .REFUSED_OVERFLOW)
	s := u64(1)
	t = rush(&s)
	refuse(r, g, tb2.op_traffic(&r.ch, &t, {0, 0}), .REFUSED_OVERFLOW)
	w := tb.ring_even(6)
	for _ in 0..<100 { _ = tb2.long_step(&w, 1) }
	caught := 0
	for i in 0..<26 {
		for k in 0..<4 {
			for d in ([2]i64{1, -1}) {
				x := w
				x.amp[i][k] += d
				caught += int(tb2.long_check(&x) == .REFUSED_NON_UNITARY)
			}
		}
	}
	check(g, caught == 208, "a changed coefficient was accepted")
	odd: tb.Ring // |1 + zeta|^2 = 2 + sqrt(2)
	odd.amp[0], odd.sde = {1, 1, 0, 0}, 1
	check(g, tb2.long_check(&odd) == .REFUSED_NON_UNITARY, "the norm check overlooks the sqrt(2) part")
	x := w
	x.amp[3][1] = tb2.LONG_MAX + 1
	refuse(r, g, tb2.op_long_walk(&r.ch, &x, 1, 1), .REFUSED_OVERFLOW)
	check(g, tb2.long_unstep(&x, 1) == .REFUSED_OVERFLOW, "a coefficient out of range was accepted")
	x = w
	x.sde = 125
	refuse(r, g, tb2.op_long_walk(&r.ch, &x, 1, 1), .REFUSED_OVERFLOW)
	y, _, _ := tb2.op_recall(&r.ch, 0, 1)
	refuse(r, g, y, .REFUSED_OVERFLOW)
	refuse(r, g, tb2.op_condensate(&r.ch, 1025, 1), .REFUSED_OVERFLOW)
	b: [12]i64 = 1
	refuse(r, g, tb2.op_seam_mode(&r.ch, &b, 0), .REFUSED_OVERFLOW)
	b[4] = 257
	refuse(r, g, tb2.op_seam_mode(&r.ch, &b, 1), .REFUSED_OVERFLOW)
	fmt.sbprintf(r.b, "\"guards\":{{\"single_changes_tried\":208,\"caught\":%d}},\n", caught)
}

g7_snapshot :: proc(g: ^Gate, receipts: []tb.Tubulin_Receipt_64, path: string) {
	check(g, cold.save(path, tb2.SEED, receipts), "cannot save the snapshot")
	back := make([]tb.Tubulin_Receipt_64, len(receipts))
	defer delete(back)
	n, v := cold.load(path, tb2.SEED, back)
	check(g, v == .OK && n == len(receipts), "the snapshot does not load")
	same := true
	for x, i in receipts { same &= x == back[i] }
	check(g, same, "a reloaded receipt differs")
	_, other := cold.load(path, tb2.SEED + 1)
	check(g, other == .HEADER, "a foreign seed was accepted")
}

g0_memory :: proc(b: ^strings.Builder, g: ^Gate, track: ^mem.Tracking_Allocator) {
	n, l, _ := damaged_run(random_lattice(1), 20, {{7, 3, 9}})
	bonds: [12]i64 = 3
	s := u64(4)
	start := rush(&s)
	ch := tb.chain_init(tb2.SEED)
	x: u64
	context.temp_allocator = context.allocator // a hidden temporary would count too
	before := track.total_allocation_count
	for i in 0..<10_000 {
		r: tb.Tubulin_Receipt_64
		switch i % 7 {
		case 0: y := l; r = tb2.op_repair(&ch, &n, &y)
		case 1: t := start; r = tb2.op_traffic(&ch, &t, tb2.POLICY_BEST)
		case 2: w := tb.ring_even(i % 13); r = tb2.op_long_walk(&ch, &w, i & 7, 4)
		case 3: r = tb2.op_route(&ch, i & 7)
		case 4: r, _, _ = tb2.op_recall(&ch, 4, u64(i))
		case 5: r = tb2.op_condensate(&ch, i64(i & 63), 20)
		case 6: r = tb2.op_seam_mode(&ch, &bonds, 2)
		}
		check(g, !tb.refused(r.status), "a hot call was refused")
		x ~= r.origin_root
	}
	allocs := track.total_allocation_count - before
	check(g, allocs == 0, "a hot call allocated")
	check(g, len(track.allocation_map) == 0, "memory leaked")
	check(g, len(track.bad_free_array) == 0, "bad free")
	check(g, track.total_allocation_count > 0, "the tracking allocator saw nothing at all")
	fmt.sbprintf(b, "\"memory\":{{\"receipt_bytes\":%d,\"hot_calls\":10000,\"hot_allocations\":%d,\"leaks\":%d,\"bad_frees\":%d,\"hot_chain\":%d}},\n",
		size_of(tb.Tubulin_Receipt_64), allocs, len(track.allocation_map), len(track.bad_free_array), x)
}
