package prismatic_gates

import "core:fmt"
import "core:strings"
import pr "../src"

// Problems and the core's answers as JSON. python/oracle.py answers the same problems with its own code.

fixtures :: proc() -> string {
	b := strings.builder_make()
	r := pr.rng_make(4242)
	sep :: proc(b: ^strings.Builder, i: int) { strings.write_string(b, "\n  " if i == 0 else ",\n  ") }
	nums :: proc(b: ^strings.Builder, v: []$T) { strings.write_string(b, "["); for x, i in v { fmt.sbprintf(b, "%s%d", "," if i > 0 else "", u64(x)) }; strings.write_string(b, "]") }
	readings :: proc(b: ^strings.Builder, o: ^pr.Observer) { strings.write_string(b, "\"obs\":["); for x, i in o.obs[:o.count] { fmt.sbprintf(b, "%s[%d,%d,%d]", "," if i > 0 else "", x.mask, x.parity, x.domain) }; strings.write_string(b, "]") }
	probes :: proc(b: ^strings.Builder, m: []pr.Probe) { strings.write_string(b, "\"menu\":["); for x, i in m { fmt.sbprintf(b, "%s[%d,%d,%d,%d]", "," if i > 0 else "", x.mask, x.cost, x.domain, x.flags) }; strings.write_string(b, "]") }
	machine :: proc(b: ^strings.Builder, m: ^pr.Machine) {
		strings.write_string(b, "{\"next\":["); for u in 0..<int(m.inputs) { if u > 0 { strings.write_string(b, ",") }; nums(b, m.next[u][:m.states]) }
		strings.write_string(b, "],\"out\":["); for u in 0..<int(m.inputs) { if u > 0 { strings.write_string(b, ",") }; nums(b, m.out[u][:m.states]) }
		strings.write_string(b, "],\"toll\":["); for u in 0..<int(m.inputs) { if u > 0 { strings.write_string(b, ",") }; nums(b, m.toll[u][:m.states]) }
		strings.write_string(b, "]}")
	}
	strings.write_string(&b, "{\"linear\": [")
	for i in 0..<300 {
		n := 2 + pr.rng_below(&r, 7)
		o, _, _ := noisy_observer(&r, n, 1 + pr.rng_below(&r, 14), 1 + i % 2, 0 if i % 3 == 0 else 1)
		q := nonzero(&r, n)
		k := i % 3
		d := pr.target_query(&o, q)
		v := pr.decide_with_faults(&o, q, k, &W.fault, 1 << 24)
		dist: [1]pr.Distance
		_ = pr.spectrum(&o, {q}, dist[:], 1 << 24)
		sep(&b, i)
		fmt.sbprintf(&b, "{{\"n\":%d,\"q\":%d,\"k\":%d,", n, q, k); readings(&b, &o)
		fmt.sbprintf(&b, ",\"plain\":[\"%v\",%d],\"support\":%d,\"witness\":%d,\"within_k\":[\"%v\",%d],\"distance\":%d}}", d.outcome, d.value, d.support, d.witness, v.outcome, v.value, dist[0].low)
	}
	strings.write_string(&b, "],\n \"plans\": [")
	for i in 0..<120 {
		n := 3 + pr.rng_below(&r, 5)
		o, _ := random_observer(&r, n, pr.rng_below(&r, 3))
		menu := random_menu(&r, n, 9, i % 2 == 0); defer delete(menu)
		for &m in menu { m.flags = u8(3 if chance(&r, 5, 6) else pr.rng_below(&r, 3)) }
		q := nonzero(&r, n)
		p := pr.budget_plan(&o, q, menu, 1 << 40, &W.plan, 1 << 26)
		sep(&b, i)
		fmt.sbprintf(&b, "{{\"n\":%d,\"q\":%d,", n, q); readings(&b, &o); strings.write_string(&b, ","); probes(&b, menu)
		fmt.sbprintf(&b, ",\"outcome\":\"%v\",\"cost\":%d,\"witness\":%d}}", p.outcome, p.cost if p.outcome == .ACQUIRABLE else 0, p.witness)
	}
	strings.write_string(&b, "],\n \"fortify\": [")
	for i in 0..<60 {
		n := 4
		o: pr.Observer; _ = pr.observer_init(&o, n)
		menu := random_menu(&r, n, 11); defer delete(menu)
		for &m, j in menu { m.domain = u8(j >> 1 if i % 2 == 0 else j) }
		q := nonzero(&r, n)
		how := pr.fort_linear(&W.fort, &o, {q}, menu, 1)
		p := pr.fort_exact(&W.fort, 1 << 26) if how == .RESOLVED else pr.Fort_Plan{outcome = how}
		sep(&b, i)
		fmt.sbprintf(&b, "{{\"n\":%d,\"q\":%d,\"k\":1,", n, q); probes(&b, menu)
		fmt.sbprintf(&b, ",\"outcome\":\"%v\",\"cost\":%d}}", p.outcome, p.cost if p.outcome == .ACQUIRABLE else 0)
	}
	strings.write_string(&b, "],\n \"nonlinear\": [")
	for i in 0..<160 {
		n := 6
		p := program_make(&r, Family(i % len(Family)), n)
		_ = pr.program_table(&p, &W.f)
		_ = pr.pop_init(&W.s, n, true)
		seen: [6]u64
		m := pr.rng_below(&r, 6)
		x := pick_bits(&r, n)
		for &v in seen[:m] { v = pick_bits(&r, n); pr.pop_observe(&W.s, v, u8(pr.par(v & x))) }
		d := pr.decide(&W.s, &W.f)
		rig := pr.Rig{reach = 63, granted = pick_bits(&r, 6), base = 2, per = 1, weight = 3}
		z := d.outcome == .AMBIGUOUS
		inst: pr.Instrument
		if z { inst, _ = pr.genesis_best(&W.s, &W.f, rig, .GLOBAL, d.u, d.v, &W.wave) }
		sep(&b, i)
		fmt.sbprintf(&b, "{{\"program\":["); for g, j in p.line[:p.count] { fmt.sbprintf(&b, "%s[\"%v\",%d,%d,%d,%d]", "," if j > 0 else "", g.op, g.a, g.b, g.c, g.mask) }
		fmt.sbprintf(&b, "],\"masks\":"); nums(&b, seen[:m]); fmt.sbprintf(&b, ",\"state\":%d,\"table\":%d,\"outcome\":\"%v\",\"value\":%d,\"granted\":%d,\"probe\":[\"%v\",%d,%d]}}", x, W.f.w[0], d.outcome, d.value, rig.granted, inst.outcome if z else pr.Outcome.RESOLVED, inst.mask, inst.cost)
	}
	strings.write_string(&b, "],\n \"calibration\": [")
	for i in 0..<100 {
		n := 4
		o: pr.Observer; _ = pr.cal_init(&o, n)
		a, off := pick_bits(&r, n), u8(pr.rng_below(&r, 2))
		lie := pr.rng_below(&r, 10)
		for j in 0..<(5 + i % 8) { x := pick_bits(&r, n); _ = pr.cal_feed(&o, x, u8(pr.par(a & x)) ~ off ~ u8(1 if j == lie && i % 2 == 0 else 0), 0, u8(j)) }
		c := pr.cal_solve(&o, 1, &W.fault, 1 << 24)
		sep(&b, i)
		strings.write_string(&b, "{"); readings(&b, &o); fmt.sbprintf(&b, ",\"outcome\":\"%v\",\"known\":%d,\"mask\":%d,\"offset\":%d}}", c.outcome, c.known, c.mask, c.offset)
	}
	strings.write_string(&b, "],\n \"equivalence\": [")
	for i in 0..<120 {
		n := 2 + pr.rng_below(&r, 7)
		x := machine_random(&r, n, 2, 2)
		y, name := machine_alias(&r, &x, pr.rng_below(&r, 4))
		if i % 2 == 0 { y.out[pr.rng_below(&r, 2)][pr.rng_below(&r, int(y.states))] ~= 1 }
		e := pr.separate(&x, &y, 1, pr.bit(int(name[0])), &W.cmp, 1 << 30)
		sep(&b, i)
		strings.write_string(&b, "{\"x\":"); machine(&b, &x); strings.write_string(&b, ",\"y\":"); machine(&b, &y)
		fmt.sbprintf(&b, ",\"b\":%d,\"outcome\":\"%v\",\"word\":", name[0], e.outcome); nums(&b, W.cmp.path[:e.length if e.outcome == .AMBIGUOUS else 0]); strings.write_string(&b, "}")
	}
	strings.write_string(&b, "],\n \"adaptive\": [")
	for i in 0..<80 {
		label: [6]u8; for &l in label { l = u8(pr.rng_below(&r, 4)) }
		tests: [5]pr.World_Test
		for &t in tests { t.cost = u32(1 + pr.rng_below(&r, 6)); for j in 0..<6 { t.reads[j] = u8(pr.rng_below(&r, 2)) } }
		_, _ = pr.static_exact(label[:], tests[:], &W.stat)
		sep(&b, i)
		strings.write_string(&b, "{\"label\":"); nums(&b, label[:]); strings.write_string(&b, ",\"tests\":["); for &t, j in tests { if j > 0 { strings.write_string(&b, ",") }; fmt.sbprintf(&b, "[%d,", t.cost); nums(&b, t.reads[:6]); strings.write_string(&b, "]") }
		c := W.stat.cost[63]
		fmt.sbprintf(&b, "],\"cost\":%d}}", -1 if c == pr.FAR else int(c))
	}
	strings.write_string(&b, "],\n \"belief\": [")
	for i in 0..<120 {
		ms: [3]pr.Machine; for &m in ms { m = machine_laws(&r) }
		w := weather_random(&r, 3)
		v: pr.Belief
		pr.belief_prior(&v, ms[:], 7, 0xFFFF)
		x := World{m = pr.rng_below(&r, 3), s = pr.rng_below(&r, 16)}
		sep(&b, i)
		strings.write_string(&b, "{\"machines\":["); for &m, j in ms { if j > 0 { strings.write_string(&b, ",") }; machine(&b, &m) }
		fmt.sbprintf(&b, "],\"faults\":%d,\"shifts\":%d,\"anywhere\":%v,\"breakable\":%d,\"patterns\":", w.faults, w.shifts, bool(w.anywhere), w.breakable); nums(&b, w.pattern[:w.patterns])
		strings.write_string(&b, ",\"switches\":"); nums(&b, w.switches[:3]); strings.write_string(&b, ",\"events\":[")
		for t in 0..<7 {
			inst := u8(1 + pr.rng_below(&r, 3)); act := pr.rng_below(&r, 3) if chance(&r, 1, 2) else -1; mask := nonzero(&r, 4)
			seen := world_step(&x, &r, ms[:], &w, act, mask, inst, 150)
			if act >= 0 { _ = pr.belief_act(&v, ms[:], &w, act, seen, inst) } else { _ = pr.belief_read(&v, ms[:], &w, mask, seen, inst) }
			fmt.sbprintf(&b, "%s[%d,%d,%d,%d]", "," if t > 0 else "", act, mask, seen, inst)
		}
		s := pr.belief_states(&v)
		strings.write_string(&b, "],\"states\":"); nums(&b, s[:3])
		d := deed_random(&r, 3, 3)
		c := pr.Contract{forbidden = pr.bit(pr.rng_below(&r, 16)), limit = u32(3 + pr.rng_below(&r, 5))}
		c.goal = (pick_bits(&r, 16) | pick_bits(&r, 16)) & ~c.forbidden
		calm := w; calm.shifts = 0 // the deed is judged in still weather here; gate G27 covers the rest
		l: pr.Layers; for k in 0..<3 { l[k][0] = s[k] }
		j := pr.judge(ms[:], l, d, c, &calm)
		strings.write_string(&b, ",\"deed\":"); nums(&b, d.act[:d.steps]); fmt.sbprintf(&b, ",\"forbidden\":%d,\"goal\":%d,\"limit\":%d,\"ruling\":\"%v\"}}", c.forbidden, c.goal, c.limit, "NONE" if j.outcome == .MODEL_MISMATCH else fmt.tprint(j.ruling))
	}
	_ = pr.circuit_space(&W.space, 3, 3, 1 << 40)
	strings.write_string(&b, "],\n \"circuits\": {\"inputs\":3,\"gates\":3,\"tables\":")
	t := make([]u64, W.space.count); for &v, i in t { v = W.space.item[i].table }
	nums(&b, t); strings.write_string(&b, ",\"sizes\":"); z := make([]u8, W.space.count); for &v, i in z { v = W.space.item[i].size }; nums(&b, z)
	strings.write_string(&b, "},\n \"laws\": [")
	for i in 0..<12 {
		ms: [2]pr.Machine; for &m in ms { m = machine_laws(&r) }
		x := ms[0]
		pr.law_table({0, 1, .XOR if i % 2 == 0 else .ADD, u8(1 + pr.rng_below(&r, 15)), u8(1 + pr.rng_below(&r, 15)), 0}, 4, &x)
		if i % 4 == 3 { pr.law_table({0, 2, .ADD, 5, 9, 1}, 4, &x) }
		h: pr.History; s := pr.rng_below(&r, 16)
		for j in 0..<34 { u := pr.rng_below(&r, 3); if j % 2 == 0 { m := nonzero(&r, 4); pr.history_add(&h, {mask = m, act = pr.NO_READING, value = u8(pr.par(m & u64(s))), instrument = 2}) } else { pr.history_add(&h, {act = u8(u), value = x.out[u][s], instrument = 3}); s = int(x.next[u][s]) } }
		w: pr.Weather
		kept, how := pr.edits_fit(&W.bench.edits, ms[:], 4, &w, &h, max(u64), 1 << 28)
		sep(&b, i)
		strings.write_string(&b, "{\"machines\":["); for &m, j in ms { if j > 0 { strings.write_string(&b, ",") }; machine(&b, &m) }
		strings.write_string(&b, "],\"events\":["); for e, j in h.event[:h.count] { fmt.sbprintf(&b, "%s[%d,%d,%d]", "," if j > 0 else "", -1 if e.act == pr.NO_READING else int(e.act), e.mask, e.value) }
		fmt.sbprintf(&b, "],\"kept\":%d,\"outcome\":\"%v\"}}", kept, how)
	}
	// Two pure states that every real symmetric two-by-two context weighs alike, and the one context that tells
	// them apart. The label "which state" is the hidden bit; a context reads it or it does not.
	strings.write_string(&b, "],\n \"no_go\": [")
	o: pr.Observer; _ = pr.observer_init(&o, 1)
	names := [4]string{"absent", "not built", "not allowed", "present"}
	for flags, i in ([4]u8{0xFF, 2, 1, 3}) {
		menu := [4]pr.Probe{{0, 1, 0, 0, 3}, {0, 1, 1, 1, 3}, {0, 1, 2, 2, 3}, {1, 1, 3, 3, flags}}
		p := pr.budget_plan(&o, 1, menu[:3 if flags == 0xFF else 4], 100, &W.plan, 1 << 20)
		sep(&b, i)
		fmt.sbprintf(&b, "{{\"complex_context\":\"%s\",\"outcome\":\"%v\"}}", names[i], p.outcome)
	}
	strings.write_string(&b, "]}\n")
	return strings.to_string(b)
}
