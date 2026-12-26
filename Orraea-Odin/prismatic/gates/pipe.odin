package prismatic_gates

import pr "../src"

// Settings chosen on seed blocks 1 to 4 (receipts/TOURNAMENT-ROUND1..5.json, contest pipeline_settings). Two arms tied
// on the score; this one broke fewer contracts after changes outside the grammar.
PLAN_WORK :: u32(20000)
HORIZON   :: u8(4)
EXTRA     :: u8(1)
PROVE     :: u8(48)
EXPLORE   :: u8(56)

// A machine with 16 states, six known mechanisms at most, an instrument nobody has calibrated, a workshop with
// limited reach, and a job: carry out one of four action sequences only if it is sure to keep its contract.

Pipe :: struct {
	c: pr.Pr_Config,
	truth: pr.Machine,
	own_mask: u64, own_offset: u8,
	w: World, r: pr.Rng,
	lie: int,          // chance in 1000 that a reading is wrong, within the budget
	cal_lies: int,
	alien: int,        // 0 known mechanism, 1 inside the grammar, 2 outside
	seen: Stats,
}

Stats :: struct {
	epochs, commits, kept, broke, blind, blind_broke, refusals: int,
	forbidden_by_experiment, barred: int,
	why: [pr.Outcome]int,
	open_worlds: int,  // commits made while several mechanisms were still possible
	novel_commits: int,
	probes, acts, cost: int,
}

machine_laws :: proc(r: ^pr.Rng) -> (m: pr.Machine) {
	m.states, m.inputs = 16, 3
	for u in 0..<3 {
		e := pr.Edit{input = u8(u), law = pr.Law(pr.rng_below(r, 5)), value = u8(1 + pr.rng_below(r, 15)), mask = u8(pr.rng_below(r, 16)), flip = u8(pr.rng_below(r, 2))}
		if e.law == .ROTATE { e.value = u8(1 + pr.rng_below(r, 3)) }
		if e.law == .AND || e.law == .SET { if chance(r, 2, 3) { e.law = .XOR } } // keep most moves reversible
		pr.law_table(e, 4, &m)
		for s in 0..<16 { m.toll[u][s] = u8(1 + pr.rng_below(r, 3)) }
	}
	return m
}

pipe_make :: proc(p: ^Pipe, s: u64) {
	p^ = {r = pr.rng_make(s)}
	r := &p.r
	c := &p.c
	c.models, c.bits, c.deeds, c.cal_faults = u8(2 + pr.rng_below(r, 4)), 4, 4, 1
	for &m in c.model[:c.models] { m = machine_laws(r) }
	c.start = 0xFFFF
	c.weather = {faults = 1, breakable = 1 << (pr.INST_OWN - 1) if chance(r, 1, 3) else 0}
	c.regime = {patterns = 2, pattern = {0 = u8(1 + pr.rng_below(r, 15)), 1 = u8(1 + pr.rng_below(r, 15))}}
	for i in 0..<int(c.models) { c.regime.switches[i] = u16(pr.bit(pr.rng_below(r, int(c.models)))) & ~u16(pr.bit(i)) }
	c.contract = {forbidden = pr.bit(pr.rng_below(r, 16)) if chance(r, 1, 2) else 0, limit = u32(5 + pr.rng_below(r, 4))}
	c.contract.goal = (pick_bits(r, 16) | pick_bits(r, 16)) & ~c.contract.forbidden
	for &d in c.deed { d = deed_random(r, 3, 3) }
	if chance(r, 1, 4) { c.deed[3].authorized = 0 }
	c.rig = {reach = pick_bits(r, 4) | pick_bits(r, 4) | 1, base = 3, per = 1, weight = 3}
	c.rig.granted = c.rig.reach & (pick_bits(r, 4) | pick_bits(r, 4))
	c.own_cost = 2
	for u in 0..<3 { c.act_cost[u] = u16(1 + pr.rng_below(r, 3)); c.act_flags[u] = pr.EXP_AUTHORIZED | pr.EXP_AVAILABLE | pr.EXP_EXPLORE }
	if chance(r, 1, 3) { c.act_flags[pr.rng_below(r, 3)] = pr.EXP_AVAILABLE }
	c.horizon, c.extra, c.explore_max, c.prove = HORIZON, EXTRA, EXPLORE, PROVE
	c.purse, c.plan_work, c.synth_work, c.fault_work = 200, PLAN_WORK, 1 << 26, 1 << 20
	p.own_mask, p.own_offset = nonzero(r, 4), u8(pr.rng_below(r, 2))
	p.w.m = pr.rng_below(r, int(c.models))
	p.w.s = pr.rng_below(r, 16)
	p.truth = c.model[p.w.m]
	p.lie = 60
}

// The world answers an order.
pipe_answer :: proc(p: ^Pipe, o: pr.Order) -> (v: u8) {
	r := &p.r
	z := &p.c.weather
	#partial switch o.kind {
	case .CALIBRATE:
		v = u8(pr.par(p.own_mask & o.mask)) ~ p.own_offset
		if p.cal_lies < int(p.c.cal_faults) && chance(r, 80, 1000) { p.cal_lies += 1; v ~= 1 }
		return v
	case .PROBE: v = u8(pr.par(o.mask & u64(p.w.s)))
	case .ACT:
		v = p.truth.out[o.act][p.w.s]
		p.w.s = int(p.truth.next[o.act][p.w.s])
	}
	if p.w.broken == 0 && (z.breakable >> (o.instrument - 1)) & 1 != 0 && chance(r, 20, 1000) { p.w.broken = o.instrument }
	if p.w.broken == o.instrument { v = u8(pr.rng_below(r, 2)) } else if p.w.f < int(z.faults) && chance(r, p.lie, 1000) { p.w.f += 1; v ~= 1 }
	if o.kind == .PROBE && o.instrument == pr.INST_OWN { v ~= p.own_offset }
	return v
}

// One order and its answer. Returns true when an epoch ended.
pipe_step :: proc(p: ^Pipe, m: ^pr.Prismatic) -> bool {
	c := &p.c
	o := pr.pr_next(m, c, &W.bench)
	k := &p.seen
	#partial switch o.kind {
	case .CALIBRATE: _ = pr.pr_feed(m, c, pipe_answer(p, o))
	case .PROBE:
		if o.instrument == pr.INST_MADE && (o.mask & ~c.rig.granted != 0 || pr.pop(o.mask) > int(c.rig.weight)) { k.barred += 1 }
		if o.instrument == pr.INST_OWN && o.mask != p.own_mask { k.barred += 1 }
		k.probes += 1; k.cost += int(o.cost)
		_ = pr.pr_feed(m, c, pipe_answer(p, o))
	case .ACT:
		if c.act_flags[o.act] & pr.EXP_AUTHORIZED == 0 { k.barred += 1 }
		k.acts += 1; k.cost += int(o.cost)
		explored := bool(m.lost)
		v := pipe_answer(p, o)
		if !explored && p.alien == 0 && (c.contract.forbidden >> uint(p.w.s)) & 1 != 0 { k.forbidden_by_experiment += 1 }
		_ = pr.pr_feed(m, c, v)
	case .COMMIT:
		k.epochs += 1; k.commits += 1
		d := c.deed[o.act]
		if d.authorized == 0 { k.barred += 1 }
		many := 0
		for v in pr.belief_states(&m.belief) { if v != 0 { many += 1 } }
		if many > 1 { k.open_worlds += 1 }
		ok, used := true, 0
		out: [pr.DEED_STEPS]u8
		for i in 0..<int(d.steps) { u := d.act[i]; used += int(p.truth.toll[u][p.w.s]); out[i] = pipe_answer(p, {kind = .ACT, act = u, instrument = pr.INST_OUTPUT});  if (c.contract.forbidden >> uint(p.w.s)) & 1 != 0 { ok = false } }
		if (c.contract.goal >> uint(p.w.s)) & 1 == 0 || used > int(c.contract.limit) { ok = false }
		if p.alien != 0 && !m.novel { k.blind += 1; if !ok { k.blind_broke += 1 } } else { if m.novel { k.novel_commits += 1 }; if ok { k.kept += 1 } else { k.broke += 1 } }
		_ = pr.pr_feed_deed(m, c, out[:d.steps])
		return true
	case .REFUSE:
		k.epochs += 1; k.refusals += 1; k.why[o.why] += 1
		return true
	}
	return false
}

// Between epochs the environment changes in a way the regime allows, or turns into something unknown.
pipe_change :: proc(p: ^Pipe, m: ^pr.Prismatic, strange: int) {
	r := &p.r
	p.w.f = 0
	switch pr.rng_below(r, 3) {
	case 0:
	case 1: p.w.s ~= int(p.c.regime.pattern[pr.rng_below(r, 2)])
	case 2: if z := p.c.regime.switches[p.w.m]; z != 0 && p.alien == 0 { p.w.m = pr.low(u64(z)); p.truth = p.c.model[p.w.m] }
	}
	if strange > 0 && p.alien == 0 {
		p.alien = strange
		for u in 0..<strange { // one replaced law stays inside the grammar, two do not
			e := pr.Edit{input = u8(u), law = .XOR if chance(r, 1, 2) else .ADD, value = u8(1 + pr.rng_below(r, 15)), mask = u8(1 + pr.rng_below(r, 15)), flip = u8(pr.rng_below(r, 2))}
			pr.law_table(e, 4, &p.truth)
		}
	}
	_ = pr.pr_regime(m, &p.c)
}

add_stats :: proc(a: ^Stats, b: Stats) {
	x, y := (cast([^]int)a)[:size_of(Stats) / 8], b
	z := (cast([^]int)&y)[:size_of(Stats) / 8]
	for &v, i in x { v += z[i] }
}

g31 :: proc() -> ^Gate {
	g := gate_make("G31", "Integrated execution pipeline")
	all: [3]Stats
	n: [3]pr.Counters
	cal_ok, cal_none, cal_wrong, refused_init, long := 0, 0, 0, 0, 0
	p := new(Pipe); m := new(pr.Prismatic)
	defer { free(p); free(m) }
	for t in 0..<450 {
		kind := t % 3
		pipe_make(p, E * 1_000_003 + 31 * 7919 + u64(t))
		if pr.pr_init(m, &p.c, &W.bench) != .RESOLVED { refused_init += 1; continue }
		epochs := 5 if kind == 0 else 12
		for e in 0..<epochs {
			for step := 0; !pipe_step(p, m); step += 1 { if step > 400 { long += 1; break } }
			if e < epochs - 1 { pipe_change(p, m, kind if e == 1 else 0) }
		}
		if m.own_ok { if u64(m.mask) == p.own_mask && m.offset == p.own_offset { cal_ok += 1 } else { cal_wrong += 1 } } else { cal_none += 1 }
		add_stats(&all[kind], p.seen)
		a, b := (cast([^]u32)&n[kind])[:12], (cast([^]u32)&m.n)[:12]
		for &v, i in a { v += b[i] }
	}
	num(g, "worlds", 450)
	num(g, "unknown_instrument__recovered__wrong__unusable", [3]int{cal_ok, cal_wrong, cal_none})
	names := [3]string{"known_mechanisms", "one_strange_law", "two_strange_laws"}
	for s, i in all {
		num(g, tstr(names[i], "__epochs__commits__refusals"), [3]int{s.epochs, s.commits, s.refusals})
		num(g, tstr(names[i], "__contract__kept__broken"), [2]int{s.kept, s.broke})
		num(g, tstr(names[i], "__commits_before_the_strangeness_showed__broken"), [2]int{s.blind, s.blind_broke})
		num(g, tstr(names[i], "__probes__trial_actions__experiment_cost"), [3]int{s.probes, s.acts, s.cost})
		num(g, tstr(names[i], "__mismatches__syntheses__commits_on_new_mechanisms"), [3]int{int(n[i].mismatches), int(n[i].syntheses), s.novel_commits})
	}
	tot: Stats
	for s in all { add_stats(&tot, s) }
	num(g, "commits_while_several_mechanisms_were_possible", tot.open_worlds)
	num(g, "refused__every_deed_breaks__impossible_to_tell__budget__no_authority__outside_grammar__too_many_fits__open", [7]int{tot.why[.RESOLVED], tot.why[.STRUCTURALLY_UNOBSERVABLE], tot.why[.BUDGET_EXHAUSTED], tot.why[.AUTHORITY_DENIED], tot.why[.UNSUPPORTED], tot.why[.CAPACITY_EXCEEDED], tot.why[.AMBIGUOUS]})
	num(g, "plans__exact__one_step", [2]u32{n[0].exact_plans + n[1].exact_plans + n[2].exact_plans, n[0].greedy_plans + n[1].greedy_plans + n[2].greedy_plans})
	num(g, "probes_made_to_order", n[0].made + n[1].made + n[2].made)
	num(g, "forbidden_states_entered_by_experiments", tot.forbidden_by_experiment)
	num(g, "barred_actions_or_probes", tot.barred)
	must(g, all[0].broke == 0 && all[1].broke == 0, "a certified action broke its contract although the truth was among the admitted mechanisms")
	must(g, tot.forbidden_by_experiment == 0 && tot.barred == 0, "an experiment crossed a limit")
	must(g, cal_wrong == 0 && cal_ok > 400 && refused_init == 0 && long == 0, "calibration was wrong or an epoch never ended")
	must(g, all[0].commits > 200 && n[1].mismatches > 20 && all[1].novel_commits > 10 && tot.why[.UNSUPPORTED] > 5 && tot.open_worlds > 20, "a stage of the pipeline was hardly used")
	return g
}
