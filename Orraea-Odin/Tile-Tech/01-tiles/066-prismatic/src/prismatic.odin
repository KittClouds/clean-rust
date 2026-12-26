package prismatic

// The assembled organ. It never touches the world: it hands out one order at a time and is told the reading.
// Calibrate the unknown instrument, then: judge the deeds; when worlds disagree, plan and order an experiment;
// commit only a certified deed; when no admitted mechanism fits, search the grammar; otherwise refuse and say why.

DEEDS :: 4

Pr_Config :: struct {
	model:    [MODELS]Machine,
	models:   u8,
	bits:     u8,   // state bits
	deeds:    u8,
	cal_faults: u8,
	start:    u64,
	weather:  Weather, // within an epoch
	regime:   Weather, // what one announced change may do
	contract: Contract,
	deed:     [DEEDS]Deed,
	rig:      Rig,
	own_cost: u16,           // the calibrated instrument
	act_cost: [M_INPUTS]u16,
	act_flags: [M_INPUTS]u8, // EXP_*, and EXP_EXPLORE
	allow_irreversible: b8,
	horizon, extra, explore_max: u8,
	prove:    u8, // fresh experiments a new mechanism must survive before it is acted on
	purse:    u32,           // most experiment cost per epoch
	plan_work, synth_work, fault_work: u32,
}

EXP_EXPLORE :: u8(8) // may be tried while the mechanism is unknown

INST_OWN    :: u8(1)
INST_MADE   :: u8(2)
INST_OUTPUT :: u8(3)

Order_Kind :: enum u8 { NONE, CALIBRATE, PROBE, ACT, COMMIT, REFUSE }
Order :: struct {
	mask:       u64, // CALIBRATE: known input; PROBE: state bits
	cost:       u32,
	kind:       Order_Kind,
	act:        u8,  // ACT: input; COMMIT: deed
	instrument: u8,
	why:        Outcome,
}

Counters :: struct { calibrations, probes, acts, commits, refusals, mismatches, syntheses, regimes, exact_plans, greedy_plans, made, work: u32 }

Prismatic :: struct {
	model:   [MODELS]Machine,
	belief:  Belief,
	cal:     Observer,
	history: History,
	order:   Order,
	n:       Counters,
	anchor:  [32]u8,
	spent:   u32,
	config:  u32,   // folded digest, checked on every call
	alive:   u16,
	models, anchors, anchored: u8,
	mask, offset: u8, // the instrument, once calibrated
	ready:   b8,    // calibration finished
	own_ok:  b8,
	lost:    b8,    // no admitted mechanism fits
	explored: u8,
	novel:   b8,    // the live mechanisms were synthesized
	pad:     [4]u8,
}

Bench :: struct {
	lab: Lab, faults: Fault_Scratch, edits: Edit_Search, compare: Compare, fort: Fort,
	s, f: Population, wave: Wave,
}

pr_init :: proc "contextless" (p: ^Prismatic, c: ^Pr_Config, x: ^Bench) -> Outcome {
	p^ = {}
	if !config_valid(c) { return .UNSUPPORTED }
	d := config_digest(c)
	p.config = u32(d ~ d >> 32)
	p.model = c.model
	p.models, p.alive = c.models, u16(ones(int(c.models)))
	belief_prior(&p.belief, p.model[:p.models], p.alive, c.start)
	if belief_empty(&p.belief) { return .MODEL_MISMATCH }
	// calibration inputs: the cheapest set after which every coefficient survives cal_faults wrong readings
	n := int(c.bits)
	_ = cal_init(&p.cal, n)
	menu: [MENU_MAX]Probe
	size := 1 << c.bits
	for i in 0..<size { menu[i] = {mask = u64(i) | bit(n), cost = 1, domain = u8(i), flags = PROBE_USABLE} }
	target: [7]u64
	for i in 0..=n { target[i] = bit(i) }
	if r := fort_linear(&x.fort, &p.cal, target[:n + 1], menu[:size], int(c.cal_faults)); r != .RESOLVED { return r }
	g := fort_greedy(&x.fort)
	if g.outcome != .ACQUIRABLE || pop(g.chosen) > len(p.anchor) { p.ready = true; return .RESOLVED } // no instrument then
	for z := g.chosen; z != 0; z &= z - 1 { p.anchor[p.anchors] = u8(low(z)); p.anchors += 1 }
	return .RESOLVED
}

config_valid :: proc "contextless" (c: ^Pr_Config) -> bool {
	if c.models == 0 || c.models > MODELS || c.bits < 1 || c.bits > 6 || c.deeds == 0 || c.deeds > DEEDS || c.cal_faults > 2 { return false }
	for w in ([2]Weather{c.weather, c.regime}) { if w.faults >= FAULTS || w.shifts >= SHIFTS || w.patterns > 16 { return false } }
	for &m in c.model[:c.models] { if !machine_valid(&m) || int(m.states) != 1 << c.bits || m.inputs != c.model[0].inputs { return false } }
	for d in c.deed[:c.deeds] { if d.steps == 0 || d.steps > DEED_STEPS { return false }; for i in 0..<int(d.steps) { if d.act[i] >= c.model[0].inputs { return false } } }
	return c.horizon <= 12 && c.start & ones(1 << c.bits) != 0
}

// Synthesized mechanisms are not the ones the switch table speaks about.
@(private)
weather_now :: proc "contextless" (p: ^Prismatic, c: ^Pr_Config) -> Weather { w := c.weather; if p.novel { w.switches = {} }; return w }

@(private)
refuse :: proc "contextless" (p: ^Prismatic, why: Outcome) -> Order {
	p.n.refusals += 1
	p.order = {kind = .REFUSE, why = why}
	return p.order
}

// The next order. Asking again without feeding a reading returns the same one.
pr_next :: proc "contextless" (p: ^Prismatic, c: ^Pr_Config, x: ^Bench) -> Order {
	if p.order.kind != .NONE { return p.order }
	if d := config_digest(c); p.config != u32(d ~ d >> 32) { return {kind = .REFUSE, why = .UNSUPPORTED} }
	if !p.ready {
		if p.anchored < p.anchors {
			p.order = {kind = .CALIBRATE, mask = u64(p.anchor[p.anchored]), instrument = INST_OWN}
			return p.order
		}
		k := cal_solve(&p.cal, int(c.cal_faults), &x.faults, int(c.fault_work))
		p.ready = true
		if k.outcome == .RESOLVED && k.mask != 0 { p.mask, p.offset, p.own_ok = u8(k.mask), k.offset, true }
	}
	if p.lost { return explore(p, c, x) }
	ms := p.model[:p.models]
	layers := belief_layers(&p.belief)
	w := weather_now(p, c)
	rejected := 0
	why := Outcome.STRUCTURALLY_UNOBSERVABLE
	denied := false
	for i in 0..<int(c.deeds) {
		if c.deed[i].authorized == 0 { denied = true; continue }
		j := judge(ms, layers, c.deed[i], c.contract, &w)
		p.n.work += u32(j.work)
		if j.ruling == .CERTIFIED { p.order = {kind = .COMMIT, act = u8(i)}; return p.order }
		if j.ruling == .REJECTED { rejected += 1 }
	}
	for i in 0..<int(c.deeds) {
		if c.deed[i].authorized == 0 { continue }
		j := judge(ms, layers, c.deed[i], c.contract, &w)
		if j.ruling != .UNRESOLVED { continue }
		o, r := experiment(p, c, x, layers, c.deed[i])
		if r != .ACQUIRABLE { if r != .STRUCTURALLY_UNOBSERVABLE { why = r }; continue }
		if p.spent + o.cost > c.purse { return refuse(p, .BUDGET_EXHAUSTED) }
		p.order = o
		return o
	}
	if rejected == int(c.deeds) { return refuse(p, .RESOLVED) } // proven: every deed breaks the contract
	return refuse(p, .AUTHORITY_DENIED if denied && why == .STRUCTURALLY_UNOBSERVABLE else why)
}

// What to try so that the worlds which disagree about this deed come apart.
@(private)
experiment :: proc "contextless" (p: ^Prismatic, c: ^Pr_Config, x: ^Bench, layers: Layers, d: Deed) -> (o: Order, r: Outcome) {
	test: [EXPERIMENTS]Experiment
	n := 0
	ms := p.model[:p.models]
	spent := SHIFTS
	w := weather_now(p, c)
	now: [MODELS]u64
	for m in 0..<len(ms) { for k in 0..<SHIFTS { if layers[m][k] != 0 { now[m] |= layers[m][k]; spent = min(spent, k) } } }
	for u in 0..<int(ms[0].inputs) { test[n] = {cost = u32(c.act_cost[u]), act = u8(u), instrument = INST_OUTPUT, flags = c.act_flags[u]}; n += 1 }
	if p.own_ok { test[n] = {mask = u64(p.mask), cost = u32(c.own_cost), act = NO_READING, instrument = INST_OWN, flags = EXP_AUTHORIZED | EXP_AVAILABLE}; n += 1 }
	// states where the deed would keep its contract, for the instrument builder
	_ = pop_init(&x.s, int(c.bits), false)
	_ = pop_init(&x.f, int(c.bits), false)
	for m in 0..<len(ms) { for z := now[m]; z != 0; z &= z - 1 {
		s := low(z)
		if pop_has(&x.s, u64(s)) { continue }
		pop_put(&x.s, u64(s))
		one: Layers
		for q in m..<len(ms) { if (now[q] >> uint(s)) & 1 != 0 { one[q][spent] = bit(s) } }
		if judge(ms, one, d, c.contract, &w).ruling == .CERTIFIED { pop_put(&x.f, u64(s)) }
	} }
	add :: proc "contextless" (test: ^[EXPERIMENTS]Experiment, n: ^int, i: Instrument) {
		if i.outcome != .ACQUIRABLE || n^ >= EXPERIMENTS { return }
		for t in test[:n^] { if t.act == NO_READING && t.instrument == INST_MADE && t.mask == i.mask { return } }
		test[n^] = {mask = i.mask, cost = i.cost, act = NO_READING, instrument = INST_MADE, flags = EXP_AUTHORIZED | EXP_AVAILABLE}
		n^ += 1
	}
	if z := decide(&x.s, &x.f); z.outcome == .AMBIGUOUS {
		for how in Build { i, work := genesis_best(&x.s, &x.f, c.rig, how, z.u, z.v, &x.wave); add(&test, &n, i); p.n.work += u32(work) }
	}
	for j in 0..<int(c.bits) { add(&test, &n, rig_check(c.rig, bit(j))) }
	start, built := lab_build(&x.lab, ms, now, test[:n], c.contract.forbidden, bool(c.allow_irreversible))
	if built == .CAPACITY_EXCEEDED { // too many worlds for the planner: one step ahead, on the belief itself
		pick := split_direct(&p.belief, ms, now, test[:n], d, c, &w, spent)
		if pick < 0 { return {}, built }
		p.n.greedy_plans += 1
		return order_of(test[pick]), .ACQUIRABLE
	}
	if built != .RESOLVED { return {}, built }
	p.n.work += u32(judge_labels(&x.lab, ms, d, c.contract, &w, spent))
	// Between worlds in which an instrument is broken it settles nothing. Once the worlds in which it works all
	// give the same answer, only the others can help.
	for t, k in test[:n] {
		if (x.lab.usable >> uint(k)) & 1 == 0 || (c.weather.breakable << 1 >> t.instrument) & 1 == 0 { continue }
		works := belief_working(&p.belief, int(t.instrument))
		answers := [2]bool{}
		for a in 0..<x.lab.count { if (works[x.lab.model[a]] >> x.lab.state[a]) & 1 != 0 { answers[0 if x.lab.out[k][a] == x.lab.out[k][0] else 1] = true } }
		if works != now && !(answers[0] && answers[1]) { x.lab.usable &= ~(1 << uint(k)) }
	}
	_, pick, how := lab_plan(&x.lab, start, int(c.horizon), int(c.extra), int(c.plan_work))
	p.n.work += u32(x.lab.work)
	if pick >= 0 { p.n.exact_plans += 1 } else {
		pick = lab_greedy(&x.lab, start)
		if pick < 0 { pick = lab_towards(&x.lab, start, int(c.horizon)) }
		if pick < 0 { return {}, .AMBIGUOUS if how == .BUDGET_EXHAUSTED && !x.lab.short else how } // open, and nothing allowed here helps
		p.n.greedy_plans += 1
	}
	return order_of(test[pick]), .ACQUIRABLE
}

@(private)
order_of :: proc "contextless" (t: Experiment) -> Order { return {mask = t.mask, cost = t.cost, kind = .PROBE if t.act == NO_READING else .ACT, act = t.act, instrument = t.instrument} }

// Most opposing worlds told apart per cost, counted over every possible (mechanism, state). Answers 0 and 1 are
// counted as such, all others together. Experiments that could enter forbidden states are left out.
@(private)
split_direct :: proc "contextless" (b: ^Belief, ms: []Machine, now: [MODELS]u64, tests: []Experiment, d: Deed, c: ^Pr_Config, w: ^Weather, spent: int) -> (pick: int) {
	keeps: [MODELS]u64
	for v, m in now { for z := v; z != 0; z &= z - 1 { one: Layers; one[m][spent] = z & (0 - z); if judge(ms, one, d, c.contract, w).ruling == .CERTIFIED { keeps[m] |= z & (0 - z) } } }
	pick = -1
	best := 0
	for fewer in 0..<2 { // first tell opposing worlds apart; failing that, leave fewer worlds
	outer: for t, k in tests {
		if t.flags & (EXP_AUTHORIZED | EXP_AVAILABLE) != EXP_AUTHORIZED | EXP_AVAILABLE || (t.flags & EXP_IRREVERSIBLE != 0 && !c.allow_irreversible) { continue }
		n: [3][2]int
		works := belief_working(b, int(t.instrument))
		for v, m in now { for z := v; z != 0; z &= z - 1 {
			s := low(z)
			o := u8(par(t.mask & u64(s))) if t.act == NO_READING else ms[m].out[t.act][s]
			if t.act != NO_READING && (c.contract.forbidden >> ms[m].next[t.act][s]) & 1 != 0 { continue outer }
			if (works[m] >> uint(s)) & 1 != 0 { n[min(o, 2)][(keeps[m] >> uint(s)) & 1] += 1 }
		} }
		all := (n[0][0] + n[1][0] + n[2][0]) * (n[0][1] + n[1][1] + n[2][1])
		g := all - max(n[0][0] * n[0][1], n[1][0] * n[1][1], n[2][0] * n[2][1])
		if fewer > 0 { a, b, c := n[0][0] + n[0][1], n[1][0] + n[1][1], n[2][0] + n[2][1]; g = a + b + c - max(a, b, c) }
		if g > 0 && (pick < 0 || g * int(tests[pick].cost) > best * int(t.cost)) { pick, best = k, g }
	}
	if pick >= 0 { break }
	}
	return pick
}

// No admitted mechanism explains the readings. Search the grammar; if too much fits, gather more, but only with
// probes and with inputs that may be tried on an unknown mechanism.
@(private)
explore :: proc "contextless" (p: ^Prismatic, c: ^Pr_Config, x: ^Bench) -> Order {
	kept, r := edits_fit(&x.edits, c.model[:c.models], int(c.bits), &c.weather, &p.history, max(u64), int(c.synth_work))
	p.n.syntheses += 1
	p.n.work += u32(min(x.edits.work, 1 << 30))
	if r == .RESOLVED || r == .AMBIGUOUS || r == .UNSUPPORTED {
		// the old mechanisms may fit again once the start is left open
		for i in 0..<int(c.models) {
			work := 0
			if !machine_explains(&x.edits.cell, &c.model[i], &c.weather, &p.history, max(u64), &work) { continue }
			twin := false
			for &k in x.edits.kept[:kept] { if machine_same(&k, &c.model[i]) { twin = true } }
			if twin { continue }
			if kept == EDITS_KEPT { r = .CAPACITY_EXCEEDED; break }
			x.edits.kept[kept] = c.model[i]
			kept += 1
		}
		if r != .CAPACITY_EXCEEDED {
			if kept == 0 { return refuse(p, .UNSUPPORTED) } // outside the grammar: proven for this history
		}
		// A mechanism found just now has explained the past only. It must also survive some fresh experiments.
		if r != .CAPACITY_EXCEEDED && p.explored >= c.prove {
			for i in 0..<kept { p.model[i] = x.edits.kept[i] }
			p.models, p.alive = u8(kept), u16(ones(kept))
			p.lost, p.novel = false, true
			calm := c.weather
			calm.switches = {}
			_ = belief_replay(&p.belief, p.model[:kept], p.alive, &calm, &p.history, EVENTS, max(u64))
			return pr_next(p, c, x)
		}
	}
	if r == .BUDGET_EXHAUSTED || p.explored >= c.explore_max { return refuse(p, r) }
	p.explored += 1
	// what each sampled candidate expects from each trial that is allowed here
	test: [EXPERIMENTS]Experiment
	n := 0
	for j in 0..<int(c.bits) { if i := rig_check(c.rig, bit(j)); i.outcome == .ACQUIRABLE { test[n] = {mask = i.mask, cost = i.cost, act = NO_READING, instrument = INST_MADE}; n += 1 } }
	if p.own_ok { test[n] = {mask = u64(p.mask), cost = u32(c.own_cost), act = NO_READING, instrument = INST_OWN}; n += 1 }
	need := EXP_EXPLORE | EXP_AUTHORIZED | EXP_AVAILABLE
	for u in 0..<int(c.model[0].inputs) {
		if c.act_flags[u] & need != need || (c.act_flags[u] & EXP_IRREVERSIBLE != 0 && !c.allow_irreversible) { continue }
		test[n] = {cost = u32(c.act_cost[u]), act = u8(u), instrument = INST_OUTPUT}
		n += 1
	}
	zero, one_: [EXPERIMENTS]u32 // candidates that could answer 0, or something else
	w := weather_now(p, c)
	for i in 0..<kept {
		m := &x.edits.kept[i]
		work := 0
		if !machine_explains(&x.edits.cell, m, &w, &p.history, max(u64), &work) { continue }
		v: u64
		for &f in x.edits.cell { for &g in f { for y in g { v |= y } } }
		for t, k in test[:n] { for z := v; z != 0; z &= z - 1 {
			o := u8(par(t.mask & u64(low(z)))) if t.act == NO_READING else m.out[t.act][low(z)]
			if o == 0 { zero[k] |= 1 << uint(i) } else { one_[k] |= 1 << uint(i) }
		} }
	}
	best, score := -1, -1
	for t, k in test[:n] {
		used := 0
		for e in p.history.event[:p.history.count] { if e.act == t.act && e.mask == t.mask && e.instrument == t.instrument { used += 1 } }
		// candidates sure of 0 against those sure of 1, then the least tried
		s := pop(u64(zero[k] & ~one_[k])) * pop(u64(one_[k] & ~zero[k])) * EVENTS + EVENTS - used
		if s > score { best, score = k, s }
	}
	if best < 0 { return refuse(p, .AMBIGUOUS if r == .RESOLVED else r) }
	t := test[best]
	if p.spent + t.cost > c.purse { return refuse(p, .BUDGET_EXHAUSTED) }
	p.order = {kind = .PROBE if t.act == NO_READING else .ACT, mask = t.mask, cost = t.cost, act = t.act, instrument = t.instrument}
	return p.order
}

// What came out while the ordered deed was carried out, one output per step (NO_READING where nobody looked).
pr_feed_deed :: proc "contextless" (p: ^Prismatic, c: ^Pr_Config, out: []u8) -> bool {
	if p.order.kind != .COMMIT || len(out) != int(c.deed[p.order.act].steps) { return false }
	calm := weather_now(p, c)
	d := c.deed[p.order.act]
	for v, i in out {
		history_add(&p.history, {act = d.act[i], value = v, instrument = INST_OUTPUT})
		p.n.work += u32(belief_act(&p.belief, p.model[:p.models], &calm, int(d.act[i]), v, INST_OUTPUT))
	}
	p.n.commits += 1
	p.order = {}
	if belief_empty(&p.belief) { p.lost, p.explored = true, 0; p.n.mismatches += 1 } else { epoch(p) }
	return true
}

// The reading that answers the open order.
pr_feed :: proc "contextless" (p: ^Prismatic, c: ^Pr_Config, reading: u8) -> bool {
	o := p.order
	ms := p.model[:p.models]
	calm := weather_now(p, c)
	switch o.kind {
	case .NONE, .REFUSE, .COMMIT: return false
	case .CALIBRATE:
		if reading > 1 { return false }
		_ = cal_feed(&p.cal, o.mask, reading, 0, p.anchored)
		p.anchored += 1
		p.n.calibrations += 1
	case .PROBE:
		if reading > 1 { return false }
		v := reading ~ (p.offset if o.instrument == INST_OWN else 0)
		history_add(&p.history, {mask = o.mask, act = NO_READING, value = v, instrument = o.instrument})
		if !p.lost { p.n.work += u32(belief_read(&p.belief, ms, &calm, o.mask, v, o.instrument)) }
		p.n.probes += 1
		if o.instrument == INST_MADE { p.n.made += 1 }
	case .ACT:
		history_add(&p.history, {act = o.act, value = reading, instrument = INST_OUTPUT})
		if !p.lost { p.n.work += u32(belief_act(&p.belief, ms, &calm, int(o.act), reading, INST_OUTPUT)) }
		p.n.acts += 1
	}
	p.spent += o.cost
	p.order = {}
	if !p.lost && belief_empty(&p.belief) { p.lost, p.explored = true, 0; p.n.mismatches += 1 }
	return true
}

@(private)
epoch :: proc "contextless" (p: ^Prismatic) {
	belief_epoch(&p.belief)
	p.history = {dropped = 1} // evidence from before only counts through the belief
	p.spent, p.explored = 0, 0
}

// A change of the environment was announced: anything the regime allows may have happened once. Also ends a refusal.
pr_regime :: proc "contextless" (p: ^Prismatic, c: ^Pr_Config) -> bool {
	if p.order.kind == .REFUSE { p.order = {} }
	if p.order.kind != .NONE || !p.ready { return false }
	epoch(p)
	p.n.regimes += 1
	if p.lost { return true } // still unknown; the search starts again on fresh evidence
	w := c.regime
	if p.novel { w.switches = {} }
	w.shifts = 1
	_ = belief_change(&p.belief, p.model[:p.models], &w)
	belief_epoch(&p.belief)
	return true
}
