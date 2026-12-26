package main

// The gates that run inside the program, and the raw numbers behind them for the independent check.

import "core:fmt"
import "core:mem"
import "core:strings"
import tb "../src"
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

next :: proc(r: ^Rng) -> u64 {
	r.s += 0x9e37_79b9_7f4a_7c15
	return tb.mix(r.s, 0)
}

draw :: proc(r: ^Rng, below: int) -> int {
	return int(u128(next(r)) * u128(below) >> 64)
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

put_list :: proc(b: ^strings.Builder, name: string, list: []$T) {
	fmt.sbprintf(b, "\"%s\":[", name)
	for x, i in list { fmt.sbprintf(b, "%s%d", "," if i > 0 else "", x) }
	fmt.sbprint(b, "],\n")
}

put_ring :: proc(b: ^strings.Builder, name: string, r: ^tb.Ring) {
	fmt.sbprintf(b, "\"%s\":{{\"sde\":%d,\"amps\":[", name, r.sde)
	for x, i in r.amp { fmt.sbprintf(b, "%s[%d,%d,%d,%d]", "," if i > 0 else "", x[0], x[1], x[2], x[3]) }
	fmt.sbprint(b, "]},\n")
}

gates_run :: proc(b: ^strings.Builder, receipts: ^[dynamic]tb.Tubulin_Receipt_64, track: ^mem.Tracking_Allocator, snapshot: string) -> int {
	g := [8]Gate{{id = "TB-G0"}, {id = "TB-G1"}, {id = "TB-G2"}, {id = "TB-G3"}, {id = "TB-G4"}, {id = "TB-G5"}, {id = "TB-G6"}, {id = "TB-G7"}}
	r := Run{b, tb.chain_init(), receipts}
	fmt.sbprintf(b, "{{\n\"package\":\"tubulina-a001\",\"authority\":\"proposed\",\"decision\":\"HOLD\",\n\"scope\":\"classical whole-number computation and models of published formulas; no claim about consciousness, biology or quantum hardware\",\n")
	g1_lattice(&r, &g[1])
	g2_instability(&r, &g[2])
	g3_motors(&r, &g[3])
	g4_waveguide(&r, &g[4])
	g5_models(&r, &g[5])
	g6_light_and_seam(&r, &g[6])
	g7_guards(&r, &g[7])
	comparisons(b, &g[7])
	g7_snapshot(&g[7], receipts[:], snapshot)
	fmt.sbprint(b, "\"receipts\":[")
	for x, i in receipts {
		fmt.sbprintf(b, "%s\n  [%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d]", "," if i > 0 else "", x.result_u64, x.aux_u64, x.metric_num_i64, x.metric_den_i64,
			x.state_epoch, x.origin_root, x.tip_len_u8, x.gtp_cap_u8, x.active_motors_u8, u8(x.organ), u8(x.status), x.version_u8, x.flags_u16, x.ops_u32, x.magic)
	}
	fmt.sbprintf(b, "],\n\"seed\":%d,\n", tb.SEED)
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

g1_lattice :: proc(r: ^Run, g: ^Gate) {
	for seam in ([2]int{tb.SEAM_SHIFT, 0}) {
		p, w := 0, u64(1) << 5
		for _ in 0..<13 { p, w = tb.helical_step_right(p, w, seam) }
		check(g, p == 0 && w == 1 << uint(5 + seam), "13 steps to the right must raise z by the seam shift")
		for _ in 0..<13 { p, w = tb.helical_step_left(p, w, seam) }
		check(g, p == 0 && w == 1 << 5, "13 steps back must end at the start")
	}
	start := STATE
	l := start
	put_list(r.b, "state", l[:])
	x := keep(r, tb.op_lattice(&r.ch, &l, 64))
	check(g, x.metric_num_i64 > 0, "64 ticks changed nothing")
	put_list(r.b, "state_after_64", l[:])
	x = keep(r, tb.op_lattice(&r.ch, &l, -64))
	check(g, l == start && x.result_u64 == tb.fingerprint(start[:]), "64 ticks back must restore every dimer")
	x = keep(r, tb.op_defect(&r.ch, &start, 6, 32, 16))
	check(g, x.metric_num_i64 == 315 && x.metric_den_i64 == 832, "one flipped dimer at (6, 32) must reach 315 of 832")
	fresh, old: [13]int
	for p in 0..<13 {
		z := read_first(p)
		fresh[p] = int(keep(r, tb.op_defect(&r.ch, &start, p, z, 1)).metric_num_i64)
		old[p] = int(keep(r, tb.op_defect(&r.ch, &start, p, z, 8)).metric_num_i64)
		check(g, fresh[p] >= 5 && fresh[p] <= 7, "a fresh cone must be 5 to 7 dimers wide")
		check(g, old[p] >= 99 && old[p] <= 123, "a cone after 8 ticks must cover 99 to 123 dimers")
	}
	check(g, old[0] == 109 && old[6] == 123 && old[12] == 99, "cones of protofilaments 0, 6 and 12")
	put_list(r.b, "fresh_cones", fresh[:])
	put_list(r.b, "old_cones", old[:])
	// All 832 places: cells that the first half-step reads, and the others
	lo, hi := [2]int{99, 99}, [2]int{}
	for p in 0..<13 {
		for z in 0..<64 {
			n := tb.defect_spread(&start, p, z, 1)
			k := (p + z) & 1 ~ 1 // 0: read first
			lo[k], hi[k] = min(lo[k], n), max(hi[k], n)
			check(g, n > 0, "a defect vanished")
		}
	}
	fmt.sbprintf(r.b, "\"fresh_ranges_read_first_and_other\":[%d,%d,%d,%d],\n", lo[0], hi[0], lo[1], hi[1])
	// What is usual: 1,000 random states
	rng := Rng{0x7B_0001}
	fmt.sbprint(r.b, "\"random_states\":{")
	totals: [2]struct { sum, lo, hi, at_least: int }
	for &t in totals { t.lo = 999 }
	for _ in 0..<1000 {
		for &w in l { w = next(&rng) }
		for ticks, k in ([2]int{8, 16}) {
			n := tb.defect_spread(&l, 6, 33 if k == 0 else 32, ticks)
			t := &totals[k]
			t.sum += n
			t.lo, t.hi = min(t.lo, n), max(t.hi, n)
			t.at_least += 1 if n >= (123 if k == 0 else 315) else 0
		}
	}
	for t, k in totals { fmt.sbprintf(r.b, "%s\"%s\":[%d,%d,%d,%d]", "," if k > 0 else "", "sum_min_max_reaching_123_after_8" if k == 0 else "sum_min_max_reaching_315_after_16", t.sum, t.lo, t.hi, t.at_least) }
	fmt.sbprint(r.b, "},\n")
}

g2_instability :: proc(r: ^Run, g: ^Gate) {
	after_storm, regrow, recap: [2]int
	for islands in 0..<2 {
		t := tb.tip_init()
		trace: [60]u8
		n := 0
		for f, k in GROW_60 {
			for _ in 0..<f.ticks {
				x := keep(r, tb.op_instability(&r.ch, &t, command_for(&t, f, islands == 1)))
				trace[n] = x.tip_len_u8
				n += 1
				check(g, x.tip_len_u8 == t.tip_len && x.gtp_cap_u8 == t.gtp_cap && !tb.refused(x.status), "instability receipt")
			}
			if k == 0 { check(g, t.tip_len == 42 && t.gtp_cap == 15, "20 ticks of growth from 2 end at 42 with a full cap") }
			if k == 1 {
				after_storm[islands] = int(t.tip_len)
				u := t // regrowth to 50, not cut off at tick 60
				for u.tip_len < 50 {
					was := u.tip_len
					tb.dynamic_instability_step(&u, {credit = 1})
					if u.tip_len == was { recap[islands] += 1 } else { regrow[islands] += 1 }
				}
			}
		}
		put_list(r.b, "trace_60_islands" if islands == 1 else "trace_60_plain", trace[:])
	}
	check(g, after_storm == {2, 16}, "a storm of 20 ticks must leave 16 with islands and 2 without")
	check(g, regrow == {24, 17}, "regrowth to 50 must take 24 growth ticks without islands and 17 with them")
	check(g, recap == {1, 1}, "one more tick for the new cap")
	t := tb.tip_init()
	trace: [200]u8
	n, ends := 0, [5]u8{}
	rescues := 0
	for f, k in GROW_200 {
		for _ in 0..<f.ticks {
			tb.dynamic_instability_step(&t, command_for(&t, f, true))
			trace[n] = t.tip_len
			n += 1
			rescues += 1 if t.rescued && t.mode == .RESCUED else 0
		}
		ends[k] = t.tip_len
		if k == 3 { check(g, t.gtp_islands == 0 && t.tip_len == 2, "50 ticks of hunger must use up all islands and end at 2") }
	}
	check(g, ends == {42, 16, 63, 2, 63}, "ends of the five regimes")
	put_list(r.b, "trace_200", trace[:])
	fmt.sbprintf(r.b, "\"growth\":{{\"after_storm\":[%d,%d],\"growth_ticks_to_50\":[%d,%d],\"recap_ticks\":[%d,%d],\"island_rescues_in_200\":%d}},\n",
		after_storm[0], after_storm[1], regrow[0], regrow[1], recap[0], recap[1], rescues)
	// Credit that arrives while the tip shrinks
	t = {tip_len = 40, mode = .CATASTROPHE, gtp_islands = 1 << 8}
	x := keep(r, tb.op_instability(&r.ch, &t, {credit = 1}))
	check(g, x.status == .OK_RESCUED && t == {tip_len = 40, gtp_cap = 6, mode = .GROWING, rescued = true, gtp_islands = 1 << 8}, "credit in flight must cap the tip where it is")
	// Two islands in reach of one step, which the schedules above never have
	t = {tip_len = 40, mode = .CATASTROPHE, gtp_islands = 1 << 35 | 1 << 38}
	x = keep(r, tb.op_instability(&r.ch, &t, {}))
	check(g, x.status == .OK_RESCUED && t.tip_len == 38 && t.gtp_islands == 1 << 35 && t.mode == .RESCUED && t.gtp_cap == 6, "the highest island must hold the tip, and only that one is used up")
	// Idle ticks wear the cap off one by one
	t = tb.tip_init()
	for i in 0..<6 {
		check(g, t.mode == .GROWING && int(t.gtp_cap) == 6 - i, "an idle tick costs one cap")
		tb.dynamic_instability_step(&t, {})
	}
	check(g, t.mode == .CATASTROPHE, "a tip without a cap must shrink")
	// Forced collapse
	t = {tip_len = 40, gtp_cap = 15}
	x = keep(r, tb.op_instability(&r.ch, &t, {force_catastrophe = true}))
	check(g, x.status == .OK_CATASTROPHE && t.gtp_cap == 0 && t.tip_len == 40, "DETACH must take the cap away")
	x = keep(r, tb.op_instability(&r.ch, &t, {}))
	check(g, x.tip_len_u8 == 34, "a shrinking tip loses 6")
	// The five commands of the bus, and all 24 combinations for the Python check
	C :: tb.Command
	check(g, tb.axon_event_to_tubulin_cmd(.DATA, .TRUE) == C{credit = 1}, "DATA")
	check(g, tb.axon_event_to_tubulin_cmd(.GRAFT, .TRUE) == C{credit = 1, plant_island = true}, "GRAFT")
	check(g, tb.axon_event_to_tubulin_cmd(.DATA, .CONTESTED) == C{credit = -1}, "CONTESTED")
	check(g, tb.axon_event_to_tubulin_cmd(.DETACH, .TRUE) == C{force_catastrophe = true}, "DETACH")
	check(g, tb.axon_event_to_tubulin_cmd(.QUIESCE, .TRUE) == C{deploy_tau_quiesce = true}, "QUIESCE")
	fmt.sbprint(r.b, "\"bridge\":[")
	for op in tb.Axon_Op_Kind {
		for e in tb.Belnap {
			c := tb.axon_event_to_tubulin_cmd(op, e)
			fmt.sbprintf(r.b, "%s[%d,%d,%d,%d,%d,%d]", "" if u8(op) + u8(e) == 0 else ",", u8(op), u8(e), c.credit, int(c.plant_island), int(c.force_catastrophe), int(c.deploy_tau_quiesce))
		}
	}
	fmt.sbprint(r.b, "],\n")
}

// Runs tick by tick with a check after each one. Then runs the same through the public operation.
traffic :: proc(r: ^Run, g: ^Gate, name: string, start: tb.Track, cut_at, cut_to: int) -> tb.Track {
	t := start
	fmt.sbprintf(r.b, "\"%s\":{{\"tip\":%d,\"cut_at\":%d,\"cut_to\":%d,\"tau\":[", name, t.tip_len, cut_at, cut_to)
	for w, p in t.tau { fmt.sbprintf(r.b, "%s%d", "," if p > 0 else "", w) }
	fmt.sbprint(r.b, "],\"start\":[")
	for m, i in t.motor[:t.count] { fmt.sbprintf(r.b, "%s[%d,%d,%d]", "," if i > 0 else "", u8(m.kind), m.p, m.z) }
	collisions, unbalanced := 0, 0
	for t.tick < 300 && tb.track_tally(&t).active > 0 {
		if t.tick == cut_at { _ = tb.track_set_tip(&t, cut_to) }
		tb.motor_step_steric_tasep(&t)
		c, torn := tb.track_audit(&t)
		k := tb.track_tally(&t)
		collisions += c + int(torn)
		unbalanced += int(k.active + k.delivered + k.detached != t.count)
	}
	check(g, collisions == 0, "two motors on one cell, or an occupancy that does not match the motors")
	check(g, unbalanced == 0, "a motor was lost or doubled")
	fmt.sbprint(r.b, "],\"end\":[")
	for m, i in t.motor[:t.count] { fmt.sbprintf(r.b, "%s[%d,%d,%d]", "," if i > 0 else "", m.p, m.z, u8(m.state)) }
	k := tb.track_tally(&t)
	fmt.sbprintf(r.b, "],\"delivered\":%d,\"detached\":%d,\"stranded\":%d,\"sidesteps\":%d,\"ticks\":%d,\"collisions\":%d}},\n", k.delivered, k.detached, k.active, t.sidesteps, t.tick, collisions)
	again := start
	_ = keep(r, tb.op_motors(&r.ch, &again, cut_at))
	check(g, tb.track_set_tip(&again, cut_to), "the tip could not be moved")
	x := keep(r, tb.op_motors(&r.ch, &again, 300))
	check(g, again == t && int(x.metric_num_i64) == k.delivered && int(x.result_u64 >> 16 & 0xFFFF) == k.detached && int(x.result_u64 >> 32) == t.sidesteps, "motor receipt")
	return t
}

g3_motors :: proc(r: ^Run, g: ^Gate) {
	t := traffic(r, g, "traffic_4", traffic_4(), 10, 28)
	M :: tb.Motor
	check(g, t.motor[0] == M{3, 15, .KINESIN, .CARGO_DELIVERED}, "the first Kinesin must pass the single Tau on the right and unload below the barricade")
	check(g, t.motor[1] == M{8, 40, .KINESIN, .CARGO_DETACHED}, "the second Kinesin must fall off when the tip collapses")
	check(g, t.motor[2] == M{5, 0, .DYNEIN, .CARGO_DELIVERED} && t.motor[3] == M{10, 0, .DYNEIN, .CARGO_DELIVERED}, "both Dyneins must reach the soma through 13 Taus")
	check(g, t.sidesteps == 1, "one sidestep")
	start := traffic_26()
	kinesins := 0
	for m in start.motor[:start.count] { kinesins += int(m.kind == .KINESIN) }
	check(g, start.count == 26 && kinesins == 16, "16 Kinesins and 10 Dyneins must fit on the track")
	t = traffic(r, g, "traffic_26", start, 18, 24)
	k := tb.track_tally(&t)
	check(g, k == {0, 16, 10} && t.sidesteps == 23, "26 motors: 16 delivered, 10 detached, none stranded, 23 sidesteps")
	// 300 random tracks with other tips, Taus and collapses
	rng := Rng{0x7B_0003}
	stranded, motors := 0, 0
	for _ in 0..<300 {
		u, _ := tb.track_init(20 + draw(&rng, 45))
		for _ in 0..<draw(&rng, 12) { u.tau[draw(&rng, 13)] |= 1 << uint(1 + draw(&rng, 60)) }
		for _ in 0..<32 { _ = tb.motor_add(&u, tb.Motor_Kind(draw(&rng, 2)), draw(&rng, 13), draw(&rng, u.tip_len)) }
		cut := draw(&rng, 40)
		for i in 0..<200 {
			if i == cut { _ = tb.track_set_tip(&u, 1 + draw(&rng, u.tip_len)) }
			tb.motor_step_steric_tasep(&u)
			c, torn := tb.track_audit(&u)
			n := tb.track_tally(&u)
			check(g, c == 0 && !torn && n.active + n.delivered + n.detached == u.count, "a random track broke a rule")
		}
		stranded += tb.track_tally(&u).active
		motors += u.count
	}
	fmt.sbprintf(r.b, "\"random_tracks\":{{\"tracks\":300,\"motors\":%d,\"still_waiting_after_200_ticks\":%d}},\n", motors, stranded)
}

// w = (u + v*sqrt(2)) over 2^sde rounds to `want` ten-thousandths.
rounds_to :: proc(u, v: i64, sde: i32, want: i64) -> bool {
	low, ok1 := tb.cmp_zsqrt2(20_000 * u, 20_000 * v, (2 * want - 1) << uint(sde), 0)
	high, ok2 := tb.cmp_zsqrt2(20_000 * u, 20_000 * v, (2 * want + 1) << uint(sde), 0)
	return ok1 && ok2 && low >= 0 && high < 0
}

g4_waveguide :: proc(r: ^Run, g: ^Gate) {
	w := tb.ring_even(6)
	start := w
	top_sde, top := i32(0), i64(0)
	for _ in 0..<16 {
		check(g, tb.ring13_walk_step_checked(&w, 1) == .OK_EXACT && tb.ring_check(&w) == .OK_EXACT, "a step lost its norm")
		top_sde, top = max(top_sde, w.sde), max(top, tb.ring_max_coeff(&w))
	}
	check(g, top_sde == 15 && top == 100, "16 steps must reach exponent 15 and coefficient 100")
	put_ring(r.b, "ring_16", &w)
	for _ in 0..<16 { check(g, tb.ring13_walk_unstep(&w, 1) == .OK_EXACT, "a step back was refused") }
	check(g, w == start, "16 steps back must restore the state bit for bit")
	x := keep(r, tb.op_waveguide(&r.ch, &w, 1, 16))
	check(g, x.status == .OK_EXACT && x.metric_num_i64 == 100 && x.metric_den_i64 == 15, "waveguide receipt")
	w = start
	x = keep(r, tb.op_waveguide(&r.ch, &w, 1, 100))
	check(g, x.status == .REFUSED_OVERFLOW && w.sde == 60 && tb.ring_max_coeff(&w) == 498_744_571, "the last safe state must have exponent 60 and coefficient 498744571")
	put_ring(r.b, "ring_last_safe", &w)
	kept := w
	check(g, tb.ring13_walk_step_checked(&w, 1) == .REFUSED_OVERFLOW && w == kept, "a refused step changed the state")
	back := 0
	for w != start && back < 100 { check(g, tb.ring13_walk_unstep(&w, 1) == .OK_EXACT, "step back from the last safe state"); back += 1 }
	check(g, back == 61, "61 steps must be possible, so step 62 is the first one refused")
	// The seam phase: what a walk of 15 steps from site 0 shows
	weights: [5][13][2]i64
	fmt.sbprint(r.b, "\"seam_weights_15\":[")
	for seam in 0..<5 {
		w = tb.ring_even(0)
		for _ in 0..<15 { check(g, tb.ring13_walk_step_checked(&w, seam) == .OK_EXACT, "a step was refused") }
		check(g, w.sde == 14, "exponent after 15 steps")
		fmt.sbprintf(r.b, "%s[", "," if seam > 0 else "")
		for p in 0..<13 {
			u, v := tb.ring_weight(&w, 1 << uint(p))
			weights[seam][p] = {u, v}
			fmt.sbprintf(r.b, "%s[%d,%d]", "," if p > 0 else "", u, v)
		}
		fmt.sbprint(r.b, "]")
	}
	fmt.sbprint(r.b, "],\n\"switch\":[")
	check(g, weights[0] != weights[2] && weights[0] == weights[4], "seam phases 0 and 2 must differ, 0 and 4 must not")
	for seam in 0..<8 {
		ports, lost := tb.seam_switch(seam), tb.seam_switch_decohered(seam)
		check(g, ports == ([2]i64{2, 2} if seam & 1 == 1 else {4, 0} if seam & 2 == 0 else {0, 4}), "ports of the seam switch")
		check(g, lost == {2, 2}, "without coherence both ports must be equal")
		fmt.sbprintf(r.b, "%s[%d,%d,%d,%d]", "," if seam > 0 else "", ports[0], ports[1], lost[0], lost[1])
	}
	fmt.sbprint(r.b, "],\n")
	// A cavity between Tau reflectors on sites 2 and 6
	WALLS  :: u16(1 << 2 | 1 << 6)
	INSIDE :: u16(0x7C)
	w = tb.ring_even(4)
	free := tb.ring_even(4)
	for _ in 0..<16 {
		check(g, tb.ring13_walk_step_checked(&w, 0, WALLS) == .OK_EXACT && tb.ring_check(&w) == .OK_EXACT, "a step in the cavity")
		u, v := tb.ring_weight(&w, ~INSIDE & 0x1FFF)
		check(g, u == 0 && v == 0, "something left the cavity")
		check(g, tb.ring13_walk_step_checked(&free, 0) == .OK_EXACT, "a free step")
	}
	u, v := tb.ring_weight(&free, ~INSIDE & 0x1FFF)
	check(g, rounds_to(u, v, free.sde, 7404), "without walls 74.04 percent must be outside")
	put_ring(r.b, "ring_cavity", &w)
	put_ring(r.b, "ring_free", &free)
	for _ in 0..<16 { check(g, tb.ring13_walk_unstep(&w, 0, WALLS) == .OK_EXACT, "a step back in the cavity") }
	check(g, w == tb.ring_even(4), "the cavity must run back to its start")
	x = keep(r, tb.op_waveguide(&r.ch, &w, 0, 16, WALLS))
	check(g, x.status == .OK_EXACT, "cavity receipt")
	// From the phase to the cargo
	for row in ([4]struct { seam: int, lost: bool, route: tb.Route, z: u64, status: tb.Status }{
		{0, false, .SYNAPSE_A_Z16, 15, .OK_DELIVERED}, {2, false, .SYNAPSE_B_Z32, 31, .OK_DELIVERED},
		{0, true, .NONE_DECOHERED, 48, .OK_DECOHERED}, {1, false, .NONE_DECOHERED, 48, .OK_DECOHERED},
	}) {
		x = keep(r, tb.op_route(&r.ch, row.seam, row.lost))
		check(g, x.result_u64 == u64(row.route) && x.aux_u64 == row.z && x.status == row.status, "route or height of delivery")
	}
}

g5_models :: proc(r: ^Run, g: ^Gate) {
	used: tb.Lattice
	sites := 0
	for pc in tb.HEX_CENTRES {
		for k in 0..<6 {
			p, z := tb.hex_site(pc, 32, k)
			check(g, used[p] >> uint(z) & 1 == 0, "two rings share a dimer")
			used[p] |= 1 << uint(z)
			sites += 1
		}
	}
	check(g, sites == 24 && used[12] == 0, "24 dimers, none on protofilament 12")
	seam_wrong := 0
	for value in u8(0)..<64 {
		l: tb.Lattice
		for pc in 0..<13 {
			l = {}
			tb.hex_write(&l, pc, 32, value)
			check(g, tb.hex_read(&l, pc, 32) == value, "a ring must read what it wrote, also across the seam")
			if pc == 12 { seam_wrong += int(tb.hex_read(&l, pc, 32, false) != value) }
		}
	}
	l: tb.Lattice
	tb.hex_write(&l, 12, 32, 0b101101)
	bent := tb.hex_read(&l, 12, 32, false)
	check(g, bent != 0b101101, "a flat read across the seam must spoil 101101")
	x := keep(r, tb.op_camkii(&r.ch, 1000, 0x7B_0005))
	raw, voted := int(x.aux_u64), int(x.result_u64)
	// Expected from the 15 percent: 626 and 831 of 1,000. Three standard deviations are 46 and 36.
	check(g, abs(raw - 626) <= 46 && abs(voted - 831) <= 36 && voted > raw, "recall is off its expected value")
	fmt.sbprintf(r.b, "\"camkii\":{{\"sites\":[")
	for pc, i in tb.HEX_CENTRES {
		for k in 0..<6 {
			p, z := tb.hex_site(pc, 32, k)
			fmt.sbprintf(r.b, "%s[%d,%d]", "" if i + k == 0 else ",", p, z)
		}
	}
	fmt.sbprintf(r.b, "],\"flat_read_of_101101\":%d,\"values_spoiled_by_flat_read\":%d,\"trials\":1000,\"rng\":%d,\"raw\":%d,\"voted\":%d}},\n", bent, seam_wrong, 0x7B_0005, raw, voted)
	// One kink from height 5 to 45, one dimer per tick
	w := u64(1) << 6 - 1
	for i in 0..=40 {
		check(g, tb.kink_walls(w) == 1 << uint(5 + i), "the kink must stay one border wide and move one dimer per tick")
		if i < 40 { w = tb.kink_step(w) }
	}
	x = keep(r, tb.op_kink(&r.ch, 1 << 6 - 1, 40))
	check(g, x.aux_u64 == 1 << 45 && x.metric_num_i64 == 1, "kink receipt")
	// Kink and antikink run into each other
	pair := u64(1) << 6 - 1 | u64(63) << 58
	w = pair
	ticks := 0
	for tb.kink_walls(w) != 0 && ticks < 64 {
		check(g, tb.kink_walls(w) == (1 << uint(5 + ticks) | 1 << uint(57 - ticks)), "two borders must approach each other")
		w = tb.kink_step(w)
		ticks += 1
	}
	check(g, ticks == 26 && w == max(u64), "the two borders must meet and vanish")
	x = keep(r, tb.op_kink(&r.ch, pair, 26))
	check(g, x.metric_num_i64 == 0 && x.metric_den_i64 == 2, "annihilation receipt")
	fmt.sbprint(r.b, "\"frohlich\":[")
	for row, i in ([5][2]i64{{4, 2105}, {8, 8053}, {16, 9868}, {32, 10_000}, {64, 10_000}}) {
		x = keep(r, tb.op_frohlich(&r.ch, row[0], 120))
		num, den := x.metric_num_i64, x.metric_den_i64
		check(g, (20_000 * num + den) / (2 * den) == row[1], "share of the lowest mode")
		e := tb.frohlich_run(row[0], 120)
		fmt.sbprintf(r.b, "%s[%d", "," if i > 0 else "", row[0])
		for v in e { fmt.sbprintf(r.b, ",%d", v) }
		fmt.sbprint(r.b, "]")
	}
	fmt.sbprint(r.b, "],\n")
}

g6_light_and_seam :: proc(r: ^Run, g: ^Gate) {
	ones: [16]i64 = 1
	tb.wht16(&ones)
	check(g, ones[0] == 16, "the bright mode must collect all 16")
	for v in ones[1:] { check(g, v == 0, "a dark mode must be empty") }
	bright, dark := 0, 0
	for k in 0..<16 {
		mode: [16]i64
		mode[k] = 1
		tb.wht16(&mode) // Walsh pattern k: an eigenvector of the matrix of ones
		out := tb.collective_decay(&mode)
		if out == mode * 16 { bright += 1; check(g, k == 0, "only the even pattern is bright") }
		if out == {} { dark += 1 }
	}
	check(g, bright == 1 && dark == 15, "one mode with rate 16, fifteen with rate 0")
	fmt.sbprint(r.b, "\"survival\":[")
	for h in 0..=16 {
		x := keep(r, tb.op_trp(&r.ch, h))
		check(g, x.metric_num_i64 == i64((16 - h) * (16 - h) + h), "overlap must be ((K - h)^2 + h) over K^2")
		check(g, x.result_u64 == (1 if h == 0 else 0), "one hit ends the coherence of a GHZ state")
		if h == 1 { check(g, (20_000 * x.metric_num_i64 + 256) / 512 == 8828, "88.28 percent after one hit") }
		if h == 4 { check(g, (20_000 * x.metric_num_i64 + 256) / 512 == 5781, "57.81 percent after four hits") }
		fmt.sbprintf(r.b, "%s[%d,%d,%d]", "," if h > 0 else "", x.metric_num_i64, x.result_u64, x.aux_u64)
	}
	check(g, tb.GHZ_BATH_SHIFT == 18, "warm bath")
	fmt.sbprint(r.b, "],\n\"seam_state\":[")
	for v, p in tb.PSI_SEAM { fmt.sbprintf(r.b, "%s[%d,%d]", "," if p > 0 else "", v[0], v[1]) }
	psi := tb.PSI_SEAM
	b := tb.ssh_bonds(13, tb.SEAM_CHIRAL)
	for v in tb.ssh_apply(&b, &psi) { check(g, v == {}, "the seam state must be a zero mode on every site") }
	whole, last_site, near := tb.gauss_weight(&psi, 0x1FFF), tb.gauss_weight(&psi, 1 << 12), tb.gauss_weight(&psi, 0x1C03)
	check(g, whole == 6826 && (20_000 * last_site + whole) / (2 * whole) == 6001 && (20_000 * near + whole) / (2 * whole) == 9004, "weight of the seam state")
	minor := tb.ssh_det(&b, true)
	check(g, minor != {}, "a second zero mode")
	fmt.sbprintf(r.b, "],\n\"ssh\":{{\"norm\":%d,\"last_site\":%d,\"corridor\":%d,\"minor\":[%d,%d],\"dets\":[", whole, last_site, near, minor[0], minor[1])
	for row, i in ([4]struct { n: int, seam: tb.Gauss, det: i128 }{{13, tb.SEAM_CHIRAL, 0}, {12, tb.SEAM_CHIRAL, 4097}, {13, tb.SEAM_REAL, 128}, {12, tb.SEAM_REAL, 3969}}) {
		b = tb.ssh_bonds(row.n, row.seam)
		det := tb.ssh_det(&b)
		check(g, det == {row.det, 0}, "determinant of a ring")
		x := keep(r, tb.op_ssh(&r.ch, row.n, row.seam))
		check(g, i128(x.aux_u64) == row.det && (x.result_u64 == 0) == (i == 0), "seam receipt")
		fmt.sbprintf(r.b, "%s[%d,%d,%d,%d,%d]", "," if i > 0 else "", row.n, row.seam[0], row.seam[1], det[0], det[1])
	}
	fmt.sbprint(r.b, "]},\n")
}

g7_guards :: proc(r: ^Run, g: ^Gate) {
	refuse :: proc(r: ^Run, g: ^Gate, x: tb.Tubulin_Receipt_64, want: tb.Status) {
		y := keep(r, x)
		check(g, y.status == want && y.result_u64 == 0 && y.aux_u64 == 0 && y.metric_num_i64 == 0 && y.metric_den_i64 == 0, "bad input accepted, or a refusal with a result")
	}
	l := STATE
	refuse(r, g, tb.op_lattice(&r.ch, &l, 1 << 21), .REFUSED_OVERFLOW)
	for c in ([5][3]int{{13, 0, 1}, {-1, 0, 1}, {0, 64, 1}, {0, -1, 1}, {0, 0, -1}}) { refuse(r, g, tb.op_defect(&r.ch, &l, c[0], c[1], c[2]), .REFUSED_OVERFLOW) }
	check(g, l == STATE, "a refused call changed the lattice")
	for c in ([3]tb.Tip{{tip_len = 1}, {tip_len = 64}, {tip_len = 9, gtp_cap = 16}}) {
		t := c
		refuse(r, g, tb.op_instability(&r.ch, &t, {credit = 1}), .REFUSED_OVERFLOW)
		check(g, t == c, "a refused call changed the tip")
	}
	_, ok0 := tb.track_init(0)
	_, ok65 := tb.track_init(65)
	t, _ := tb.track_init(10)
	refuse(r, g, tb.op_motors(&r.ch, &t, 5), .REFUSED_OVERFLOW)
	t.tau[4] |= 1 << 4
	check(g, !ok0 && !ok65 && tb.motor_add(&t, .KINESIN, 3, 3) && !tb.motor_add(&t, .DYNEIN, 3, 3) && !tb.motor_add(&t, .KINESIN, 4, 4) && tb.motor_add(&t, .DYNEIN, 4, 4) &&
		!tb.motor_add(&t, .KINESIN, 13, 0) && !tb.motor_add(&t, .KINESIN, 0, 10) && !tb.motor_add(&t, .KINESIN, 0, -1) && !tb.track_set_tip(&t, 0), "bad motor or tip accepted")
	t.occupied[0] |= 1
	refuse(r, g, tb.op_motors(&r.ch, &t, 5), .REFUSED_OVERFLOW)
	t.occupied[0] = 0
	t.motor[1] = t.motor[0]
	refuse(r, g, tb.op_motors(&r.ch, &t, 5), .REFUSED_OVERFLOW)
	// Every single coefficient of a walk, changed by one
	w := tb.ring_even(6)
	for _ in 0..<16 { _ = tb.ring13_walk_step_checked(&w, 1) }
	caught := 0
	for i in 0..<26 {
		for k in 0..<4 {
			for d in ([2]i64{1, -1}) {
				x := w
				x.amp[i][k] += d
				caught += int(tb.ring_check(&x) == .REFUSED_NON_UNITARY)
			}
		}
	}
	check(g, caught == 208, "a changed coefficient was accepted")
	x := w
	x.amp[0][0] += 1
	refuse(r, g, tb.op_waveguide(&r.ch, &x, 1, 1), .REFUSED_NON_UNITARY)
	odd: tb.Ring // |1 + zeta|^2 = 2 + sqrt(2)
	odd.amp[0], odd.sde = {1, 1, 0, 0}, 1
	check(g, tb.ring_check(&odd) == .REFUSED_NON_UNITARY, "the norm check overlooks the sqrt(2) part")
	for big in ([3]i64{tb.SAFE_M_I128 + 1, -tb.SAFE_M_I128 - 1, max(i64)}) {
		x = w
		x.amp[5][2] = big
		kept := x
		check(g, tb.ring13_walk_step_checked(&x, 1) == .REFUSED_OVERFLOW && tb.ring13_walk_unstep(&x, 1) == .REFUSED_OVERFLOW && x == kept, "a coefficient out of range was accepted")
	}
	for sde in ([3]i32{-1, 61, max(i32)}) {
		x = w
		x.sde = sde
		refuse(r, g, tb.op_waveguide(&r.ch, &x, 1, 1), .REFUSED_OVERFLOW)
	}
	refuse(r, g, tb.op_camkii(&r.ch, 0, 1), .REFUSED_OVERFLOW)
	refuse(r, g, tb.op_frohlich(&r.ch, -1, 5), .REFUSED_OVERFLOW)
	refuse(r, g, tb.op_kink(&r.ch, 1, 65), .REFUSED_OVERFLOW)
	refuse(r, g, tb.op_trp(&r.ch, 17), .REFUSED_OVERFLOW)
	refuse(r, g, tb.op_ssh(&r.ch, 14, {1, 0}), .REFUSED_OVERFLOW)
	fmt.sbprintf(r.b, "\"guards\":{{\"single_changes_tried\":208,\"caught\":%d}},\n", caught)
}

// The comparator on values up to its limits, for the Python check.
comparisons :: proc(b: ^strings.Builder, g: ^Gate) {
	r := Rng{0x7B_0007}
	fmt.sbprint(b, "\"comparisons\":[")
	pu, pv := i64(1), i64(1) // best approximations of sqrt(2): pu over pv, the hardest cases
	for i in 0..<300 {
		c: [4]i64
		if i < 80 {
			if i & 1 == 0 && i > 0 && pu < 1 << 61 { pu, pv = pu + pv << 1, pu + pv }
			c = {pu, 0, 0, pv} if i & 1 == 0 else {0, pv, pu, 0}
		} else {
			lim := uint(4 + draw(&r, 60))
			for &x in c { x = i64(next(&r)) >> (64 - lim) }
			if i & 7 == 0 { c[2], c[3] = c[0], c[1] }
		}
		s, ok := tb.cmp_zsqrt2(c[0], c[1], c[2], c[3])
		back, ok2 := tb.cmp_zsqrt2(c[2], c[3], c[0], c[1])
		check(g, ok == ok2 && s == -back, "comparison is not antisymmetric")
		fmt.sbprintf(b, "%s\n  [%d,%d,%d,%d,%d,%v]", "," if i > 0 else "", c[0], c[1], c[2], c[3], s, ok)
	}
	fmt.sbprint(b, "],\n")
}

g7_snapshot :: proc(g: ^Gate, receipts: []tb.Tubulin_Receipt_64, path: string) {
	check(g, cold.save(path, tb.SEED, receipts), "cannot save the snapshot")
	back := make([]tb.Tubulin_Receipt_64, len(receipts))
	defer delete(back)
	n, v := cold.load(path, tb.SEED, back)
	check(g, v == .OK && n == len(receipts), "the snapshot does not load")
	same := true
	for x, i in receipts { same &= x == back[i] }
	check(g, same, "a reloaded receipt differs")
	_, other := cold.load(path, tb.SEED + 1)
	check(g, other == .HEADER, "a foreign seed was accepted")
}

g0_memory :: proc(b: ^strings.Builder, g: ^Gate, track: ^mem.Tracking_Allocator) {
	check(g, size_of(tb.Tubulin_Receipt_64) == 64 && align_of(tb.Tubulin_Receipt_64) == 64, "receipt layout")
	l, tip := STATE, tb.tip_init()
	ch := tb.chain_init()
	x: u64
	context.temp_allocator = context.allocator // a hidden temporary would count too
	before := track.total_allocation_count
	for i in 0..<10_000 {
		r: tb.Tubulin_Receipt_64
		switch i % 11 {
		case 0: r = tb.op_lattice(&ch, &l, 1)
		case 1: r = tb.op_defect(&ch, &l, i % 13, i & 63, 2)
		case 2: r = tb.op_instability(&ch, &tip, {credit = 1 if i & 32 == 0 else -1})
		case 3: t := traffic_26(); r = tb.op_motors(&ch, &t, 100)
		case 4: w := tb.ring_even(i % 13); r = tb.op_waveguide(&ch, &w, i & 7, 4)
		case 5: r = tb.op_route(&ch, i & 7)
		case 6: r = tb.op_camkii(&ch, 4, u64(i))
		case 7: r = tb.op_frohlich(&ch, i64(i & 63), 20)
		case 8: r = tb.op_kink(&ch, u64(i), 8)
		case 9: r = tb.op_trp(&ch, i & 15)
		case 10: r = tb.op_ssh(&ch, 12 + i & 1, tb.SEAM_CHIRAL)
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
