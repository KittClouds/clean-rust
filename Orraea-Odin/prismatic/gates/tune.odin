package prismatic_gates

// The tournaments. Every arm sees the same problems. Results and work counts repeat exactly for a seed block;
// microseconds are read from the clock and stand apart. Arms that lost stay in the receipt.

import "core:fmt"
import "core:strings"
import "core:time"
import pr "../src"

Arm :: struct { name: string, result, work: int, ns: i64, note: string }

contest :: proc(b: ^strings.Builder, name, problems, result: string, arms: []Arm) {
	if strings.to_string(b^)[strings.builder_len(b^) - 1] != '{' { strings.write_string(b, ",") }
	fmt.sbprintf(b, "\n %q: {{\"problems\": %q, \"result\": %q, \"arms\": {{", name, problems, result)
	for a, i in arms {
		fmt.sbprintf(b, "%s\n  %q: {{\"result\": %d, \"work\": %d, \"microseconds\": %d", "," if i > 0 else "", a.name, a.result, a.work, a.ns / 1000)
		if a.note != "" { fmt.sbprintf(b, ", \"note\": %q", a.note) }
		strings.write_string(b, "}")
	}
	strings.write_string(b, "}}")
}

clock :: proc(a: ^Arm, t: time.Tick) { a.ns += time.duration_nanoseconds(time.tick_since(t)) }

// Reduced elimination over any word type, and over one byte per bit. Returns the rank; counts row additions.
rank_words :: proc($T: typeid, $N: int, rows: [][N]T, n: int, work: ^int) -> (rank: int) {
	w := size_of(T) * 8
	for c in 0..<n {
		k, s := c / w, uint(c % w)
		p := -1
		for i in rank..<len(rows) { if (rows[i][k] >> s) & 1 != 0 { p = i; break } }
		if p < 0 { continue }
		rows[rank], rows[p] = rows[p], rows[rank]
		pivot := rows[rank]
		for &v, i in rows { if i != rank && (v[k] >> s) & 1 != 0 { v = v ~ pivot; work^ += N } }
		rank += 1
	}
	return rank
}
rank_bytes :: proc(rows: [][]u8, n: int, work: ^int) -> (rank: int) {
	for c in 0..<n {
		p := -1
		for i in rank..<len(rows) { if rows[i][c] != 0 { p = i; break } }
		if p < 0 { continue }
		rows[rank], rows[p] = rows[p], rows[rank]
		for v, i in rows { if i != rank && v[c] != 0 { for x, j in rows[rank] { v[j] ~= x }; work^ += n } }
		rank += 1
	}
	return rank
}
// Rows as sorted lists of set columns; adding two rows is a merge.
rank_sparse :: proc(rows: [][dynamic]u8, n: int, work: ^int) -> (rank: int) {
	has :: proc(r: [dynamic]u8, c: int) -> bool { for x in r { if int(x) == c { return true }; if int(x) > c { return false } }; return false }
	for c in 0..<n {
		p := -1
		for i in rank..<len(rows) { if has(rows[i], c) { p = i; break } }
		if p < 0 { continue }
		rows[rank], rows[p] = rows[p], rows[rank]
		for &v, i in rows {
			if i == rank || !has(v, c) { continue }
			o := make([dynamic]u8, 0, len(v) + len(rows[rank]))
			a, b := v[:], rows[rank][:]
			for len(a) > 0 || len(b) > 0 {
				work^ += 1
				if len(b) == 0 || (len(a) > 0 && a[0] < b[0]) { append(&o, a[0]); a = a[1:] } else if len(a) == 0 || b[0] < a[0] { append(&o, b[0]); b = b[1:] } else { a, b = a[1:], b[1:] }
			}
			delete(v); v = o
		}
		rank += 1
	}
	return rank
}

tune_linear :: proc(b: ^strings.Builder) {
	r := seed(101)
	for wide in 0..<2 {
		n := 32 if wide == 0 else 64
		a := [4]Arm{{name = "32-bit words"}, {name = "64-bit words"}, {name = "4 x 64-bit words"}, {name = "one byte per bit"}}
		for _ in 0..<400 {
			src: [64]u64
			for &v in src[:n] { v = pick_bits(&r, n) }
			w32: [64][2]u32; w64: [64][1]u64; w256: [64][4]u64; by: [64][64]u8; rows: [64][]u8
			for v, i in src[:n] { w32[i] = {u32(v), u32(v >> 32)}; w64[i] = {v}; w256[i] = {v, 0, 0, 0}; for j in 0..<n { by[i][j] = u8(v >> uint(j)) & 1 }; rows[i] = by[i][:n] }
			t := time.tick_now(); a[0].result += rank_words(u32, 2, w32[:n], n, &a[0].work); clock(&a[0], t)
			t = time.tick_now(); a[1].result += rank_words(u64, 1, w64[:n], n, &a[1].work); clock(&a[1], t)
			t = time.tick_now(); a[2].result += rank_words(u64, 4, w256[:n], n, &a[2].work); clock(&a[2], t)
			t = time.tick_now(); a[3].result += rank_bytes(rows[:n], n, &a[3].work); clock(&a[3], t)
		}
		contest(b, "bitset_width_32_unknowns" if wide == 0 else "bitset_width_64_unknowns", "400 square random systems", "sum of ranks (must agree); work = words added", a[:])
	}
	for part in 0..<2 {
		a := [2]Arm{{name = "dense rows"}, {name = "sorted index lists"}}
		for _ in 0..<200 {
			w: [48][1]u64; s: [48][dynamic]u8
			for i in 0..<48 { if part == 0 { w[i][0] = pr.bit(pr.rng_below(&r, 64)) | pr.bit(pr.rng_below(&r, 64)) } else { w[i][0] = pr.rng_u64(&r) }; s[i] = make([dynamic]u8); for j in 0..<64 { if (w[i][0] >> uint(j)) & 1 != 0 { append(&s[i], u8(j)) } } }
			t := time.tick_now(); a[0].result += rank_words(u64, 1, w[:], 64, &a[0].work); clock(&a[0], t)
			t = time.tick_now(); a[1].result += rank_sparse(s[:], 64, &a[1].work); clock(&a[1], t)
			for x in s { delete(x) }
		}
		contest(b, "row_form_at_2_bits_per_row" if part == 0 else "row_form_at_32_bits_per_row", "200 systems of 48 rows in 64 unknowns", "sum of ranks (must agree); work = words or list entries touched", a[:])
	}
	{
		a := [2]Arm{{name = "incremental"}, {name = "rebuilt after every reading"}}
		c := [2]Arm{{name = "dependencies updated on retirement"}, {name = "rebuilt after every retirement"}}
		for _ in 0..<200 {
			o, p: pr.Observer
			_ = pr.observer_init(&o, 48); _ = pr.observer_init(&p, 48)
			obs: [64]pr.Obs
			for &x, i in obs { x = {mask = pick_bits(&r, 48), domain = u8(i)} }
			t := time.tick_now(); for x in obs { _, _ = pr.observe(&o, x) }; clock(&a[0], t)
			t = time.tick_now(); for x in obs { _, _ = pr.observe(&p, x); pr.observer_rebuild(&p) }; clock(&a[1], t)
			a[0].work += 64; a[1].work += 65 * 32
			a[0].result += pr.observer_rank(&o); a[1].result += pr.observer_rank(&p)
			t = time.tick_now(); for k in 0..<32 { _ = pr.observer_retire(&o, k * 2, .RETIRED) }; clock(&c[0], t)
			t = time.tick_now(); for k in 0..<32 { p.obs[k * 2].state = .RETIRED; pr.observer_rebuild(&p) }; clock(&c[1], t)
			c[0].work += 32; for k in 0..<32 { c[1].work += 63 - k }
			c[0].result += pr.observer_rank(&o); c[1].result += pr.observer_rank(&p)
		}
		contest(b, "basis_upkeep_adding", "200 streams of 64 readings, 48 unknowns", "sum of ranks (must agree); work = readings reduced", a[:])
		contest(b, "basis_upkeep_retiring", "32 of 64 readings retired", "sum of ranks (must agree); work = readings reduced", c[:])
	}
	{ // which readings add up to a decision: carried along, or worked out again when somebody asks
		a := [2]Arm{{name = "carried with every row"}, {name = "worked out when asked", note = "keeps no source sets (576 bytes less); asking costs a second elimination on the turned system"}}
		for _ in 0..<200 {
			o, x := random_observer(&r, 48, 60)
			_ = x
			for _ in 0..<8 {
				q: u64
				for i in 0..<60 { if chance(&r, 1, 2) { q ~= o.obs[i].mask } }
				t := time.tick_now()
				d := pr.target_query(&o, q)
				clock(&a[0], t)
				if pr.verify_support(&o, q, d.support, d.value) { a[0].result += 1 }
				a[0].work += pr.pop(q & o.pivots)
				t = time.tick_now()
				rows: [48][1]u64 // unknowns = the 60 readings, right side in bit 60
				for j in 0..<48 { for i in 0..<60 { rows[j][0] |= ((o.obs[i].mask >> uint(j)) & 1) << uint(i) }; rows[j][0] |= ((q >> uint(j)) & 1) << 60 }
				k := rank_words(u64, 1, rows[:], 60, &a[1].work)
				s: u64
				for v in rows[:k] { if (v[0] >> 60) & 1 != 0 { s |= pr.bit(pr.low(v[0])) } }
				clock(&a[1], t)
				if pr.verify_support(&o, q, s, d.value) { a[1].result += 1 }
			}
		}
		contest(b, "provenance", "1600 decisions over 60 readings", "valid certificates", a[:])
	}
}

tune_search :: proc(b: ^strings.Builder) {
	r := seed(102)
	regimes := [4][2]int{{6, 14}, {8, 40}, {16, 60}, {40, 22}}
	names := [4]string{"acquisition_6_open_bits_14_probes", "acquisition_8_open_bits_40_probes", "acquisition_16_open_bits_60_probes", "acquisition_40_open_bits_22_probes"}
	for z, k in regimes {
		a := [5]Arm{{name = "sweep over the quotient"}, {name = "shortest path over the quotient"}, {name = "two halves of the menu"}, {name = "automatic"}, {name = "every subset of the menu"}}
		done: [5]int
		for i in 0..<20 {
			o, _ := random_observer(&r, z[0], 0)
			menu := random_menu(&r, z[0], z[1]); defer delete(menu)
			q: u64
			for j in 0..<5 { q ~= menu[j * 2].mask }
			for m, j in ([4]pr.Method{.SWEEP, .DIJKSTRA, .MEET, .AUTO}) {
				t := time.tick_now()
				p := pr.budget_plan(&o, q, menu, 1 << 40, &W.plan, 1 << 26, m)
				clock(&a[j], t)
				if p.exact { a[j].result += int(p.cost); a[j].work += p.work; done[j] += 1 }
			}
			if z[1] <= 14 && i < 20 { t := time.tick_now(); a[4].result += ref_plan(&o, q, menu); clock(&a[4], t); a[4].work += 1 << uint(z[1]); done[4] += 1 }
		}
		for &x, j in a { x.note = fmt.tprintf("%d of 20 solved exactly", done[j]) }
		contest(b, names[k], "20 menus", "total cost of the exact plans", a[:])
	}
	ranks := [4]int{4, 8, 13, 18}
	names2 := [4]string{"decoding_rank_4", "decoding_rank_8", "decoding_rank_13", "decoding_rank_18"}
	for n, k in ranks {
		a := [3]Arm{{name = "fault patterns by syndrome"}, {name = "every state"}, {name = "automatic"}}
		for _ in 0..<60 {
			o, _, _ := noisy_observer(&r, n, 40, 1, 2)
			q := nonzero(&r, n)
			for &x, j in a {
				t := time.tick_now()
				v: pr.Verdict
				switch j { case 0: W.fault.ready = false; v = pr.aegis_decide(&o, q, 2, &W.fault, 1 << 24); case 1: v = pr.aegis_decide_states(&o, q, 2, 1 << 24); case 2: W.fault.ready = false; v = pr.decide_with_faults(&o, q, 2, &W.fault, 1 << 24) }
				clock(&x, t)
				x.work += v.work
				if v.outcome == .RESOLVED { x.result += 1 }
			}
		}
		contest(b, names2[k], "60 systems, 40 readings, 2 wrong, table built fresh", "decisions resolved (must agree)", a[:])
	}
	{
		a := [3]Arm{{name = "greedy"}, {name = "greedy with repair"}, {name = "exact"}}
		c := [2]Arm{{name = "all distinctions listed"}, {name = "distinctions made on demand"}}
		for _ in 0..<120 {
			o: pr.Observer
			_ = pr.observer_init(&o, 5)
			menu := random_menu(&r, 5, 18); defer delete(menu)
			if pr.fort_linear(&W.fort, &o, {nonzero(&r, 5)}, menu, 1) != .RESOLVED { continue }
			if pr.fort_greedy(&W.fort).outcome != .ACQUIRABLE { continue }
			for &x, j in a { t := time.tick_now(); p := pr.fort_greedy(&W.fort, j == 1) if j < 2 else pr.fort_exact(&W.fort, 1 << 26); clock(&x, t); x.result += int(p.cost); x.work += p.work }
		}
		contest(b, "fortification", "up to 120 menus of 18 probes, one fault", "total cost", a[:])
		for i in 0..<120 {
			n := 8
			p := program_make(&r, Family(i % len(Family)), n)
			_ = pr.program_table(&p, &W.f)
			_ = pr.pop_init(&W.s, n, true)
			menu := random_menu(&r, n, 14, true); defer delete(menu)
			t := time.tick_now()
			c[0].work += pr.distinctions(&W.s, &W.f, &W.d)
			if pr.fort_distinctions(&W.fort, &W.d, menu, 0) == .RESOLVED { p := pr.fort_exact(&W.fort, 1 << 26); if p.outcome == .ACQUIRABLE { c[0].result += int(p.cost) }; c[0].work += p.work } else { c[0].note = "some sets did not fit" }
			clock(&c[0], t)
			t = time.tick_now()
			q, _ := pr.fort_lazy(&W.fort, &W.s, &W.f, menu, &W.lazy, 1 << 26)
			clock(&c[1], t)
			if q.outcome == .ACQUIRABLE { c[1].result += int(q.cost) }
			c[1].work += q.work
		}
		contest(b, "distinctions", "120 nonlinear decisions over 8 bits, 14 probes", "total cost of the exact plans", c[:])
	}
	{
		a: [3]Arm
		rig := pr.Rig{reach = 0x3FF, granted = 0x3FF, base = 2, per = 1, weight = 10}
		for i in 0..<300 {
			n := 8
			p := program_make(&r, Family(i % len(Family)), n)
			_ = pr.program_table(&p, &W.f)
			x := pick_bits(&r, n)
			for how, j in pr.Build {
				a[j].name = fmt.tprint(how)
				t := time.tick_now()
				_ = pr.pop_init(&W.s, n, true)
				for _ in 0..<40 {
					d := pr.decide(&W.s, &W.f)
					if d.outcome != .AMBIGUOUS { break }
					i, w := pr.genesis_best(&W.s, &W.f, rig, how, d.u, d.v, &W.wave)
					a[j].result += int(i.cost); a[j].work += w
					pr.pop_observe(&W.s, i.mask, u8(pr.par(i.mask & x)))
				}
				clock(&a[j], t)
			}
		}
		contest(b, "instrument_synthesis", "300 nonlinear decisions over 8 bits", "total probe cost", a[:])
	}
	{
		sizes := [3]int{8, 12, 16}
		titles := [3]string{"decision_form_8_inputs", "decision_form_12_inputs", "decision_form_16_inputs"}
		for n, k in sizes {
			a := [3]Arm{{name = "stored table"}, {name = "64 states at a time, on demand"}, {name = "decision diagram"}}
			for i in 0..<80 {
				p := program_make(&r, Family(i % 7), n)
				obs: [4]u64
				for &v in obs { v = nonzero(&r, n) }
				t := time.tick_now()
				_ = pr.pop_init(&W.s, n, true)
				for v in obs { pr.pop_observe(&W.s, v, 0) }
				kept := W.s
				clock(&a[0], t)
				a[1].ns += time.duration_nanoseconds(time.tick_since(t))
				t = time.tick_now()
				_ = pr.program_table(&p, &W.f)
				d := pr.decide(&kept, &W.f)
				clock(&a[0], t)
				a[0].work += int(W.f.words); if d.outcome == .RESOLVED { a[0].result += 1 }
				t = time.tick_now()
				e, w := pr.decide_program(&kept, &p)
				clock(&a[1], t)
				a[1].work += w; if e.outcome == .RESOLVED { a[1].result += 1 }
				t = time.tick_now()
				pr.bdd_init(&W.bdd)
				s := u16(1)
				for v in obs { s = pr.bdd_ite(&W.bdd, s, pr.bdd_parity(&W.bdd, v, 0), 0) }
				if f, ok := pr.bdd_program(&W.bdd, &p); ok { if pr.bdd_decide(&W.bdd, s, f).outcome == .RESOLVED { a[2].result += 1 } } else { a[2].note = "some did not fit" }
				clock(&a[2], t)
				a[2].work += int(W.bdd.count)
			}
			contest(b, titles[k], "80 structured decisions after 4 probes", "decisions resolved (must agree); work = 64-state blocks or diagram nodes", a[:])
		}
	}
}

tune_dynamic :: proc(b: ^strings.Builder) {
	r := seed(103)
	for part in 0..<2 {
		a := [2]Arm{{name = "product search"}, {name = "partition refinement"}}
		for _ in 0..<200 {
			x := machine_random(&r, 24, 3, 2)
			y, name := machine_alias(&r, &x, 6)
			if part == 1 { y.out[pr.rng_below(&r, 3)][pr.rng_below(&r, 30)] ~= 1 }
			t := time.tick_now(); e := pr.separate(&x, &y, 1, pr.bit(int(name[0])), &W.cmp, 1 << 30); clock(&a[0], t)
			a[0].work += e.work; if e.outcome == .RESOLVED { a[0].result += 1 }
			c: pr.Classes
			t = time.tick_now(); _ = pr.refine(&x, &y, &c); clock(&a[1], t)
			a[1].work += c.work; if c.of[0] == c.of[24 + int(name[0])] { a[1].result += 1 }
		}
		contest(b, "equivalence_same_behaviour" if part == 0 else "equivalence_one_output_changed", "200 machine pairs, 24 and 30 states", "pairs called equivalent (must agree); work = state pairs or class updates", a[:])
	}
	{
		a := [4]Arm{{name = "adaptive, exact"}, {name = "fixed set, exact"}, {name = "one step ahead"}, {name = "two steps ahead"}}
		runs := 0
		for _ in 0..<200 {
			n := 8
			label: [8]u8
			for &l in label { l = u8(pr.rng_below(&r, n)) }
			tests: [8]pr.World_Test
			for &t in tests { t.cost = u32(1 + pr.rng_below(&r, 6)); for i in 0..<n { t.reads[i] = u8(pr.rng_below(&r, 3)) } }
			all := u32(255)
			t := time.tick_now(); w, _ := pr.static_exact(label[:], tests[:], &W.stat); clock(&a[0], t)
			if W.stat.cost[all] == pr.FAR { continue }
			runs += 1
			a[0].work += w; a[0].result += int(W.stat.cost[all])
			t = time.tick_now(); f := pr.static_fixed(&W.fort, label[:], tests[:], 1 << 24); clock(&a[1], t)
			a[1].work += f.work; a[1].result += int(f.cost)
			for depth in 1..=2 {
				worst := 0
				for x in 0..<n {
					set, c := all, 0
					for _ in 0..<16 {
						if pr.agreed(label[:], set) { break }
						t = time.tick_now()
						k: int
						if depth == 1 { k = pr.static_greedy(label[:], tests[:], set) } else { _, k = pr.static_ahead(label[:], tests[:], set, 2) }
						clock(&a[1 + depth], t)
						a[1 + depth].work += len(tests)
						if k < 0 { break }
						c += int(tests[k].cost)
						part := u32(0)
						for i in 0..<n { if (set >> uint(i)) & 1 != 0 && tests[k].reads[i] == tests[k].reads[x] { part |= 1 << uint(i) } }
						set = part
					}
					worst = max(worst, c)
				}
				a[1 + depth].result += worst
			}
		}
		contest(b, "experiment_planning", fmt.tprintf("%d of 200 label problems with 8 worlds and 8 tests can be solved", runs), "sum of worst-case costs", a[:])
	}
	{
		_ = pr.circuit_space(&W.space, 5, 3, 1 << 40)
		a := [3]Arm{{name = "question that splits the survivors best"}, {name = "smallest guess, corrected by counterexamples", note = "the counterexamples come from a teacher who knows the truth and has to compare whole functions"}, {name = "all 32 rows, then look up"}}
		for _ in 0..<200 {
			truth := W.space.item[pr.rng_below(&r, W.space.count)].table
			seen, val: u64
			t := time.tick_now()
			for _ in 0..<33 { f := pr.circuit_fit(&W.space, seen, val); a[0].work += W.space.count; if f.outcome != .AMBIGUOUS { break }; seen |= pr.bit(f.ask); val |= truth & pr.bit(f.ask); a[0].result += 1 }
			clock(&a[0], t)
			t = time.tick_now()
			seen, val = 0, 0
			for at := 0; at >= 0; { was := at; at = pr.circuit_guess(&W.space, seen, val, at); a[1].work += at - was + 1; d := W.space.item[at].table ~ truth; if d == 0 { break }; a[1].result += 1; seen |= d & (0 - d); val |= truth & d & (0 - d) }
			clock(&a[1], t)
			t = time.tick_now()
			f := pr.circuit_fit(&W.space, max(u64) >> 32, truth)
			clock(&a[2], t)
			a[2].work += W.space.count
			a[2].result += 32 if f.outcome == .RESOLVED else 1000
		}
		contest(b, "mechanism_synthesis", "200 functions of 5 inputs", "answers needed", a[:])
	}
}

// Whole pipeline under different settings. result = kept - 5 * broken commitments on a mechanism found by search.
tune_pipeline :: proc(b: ^strings.Builder) {
	p := new(Pipe); m := new(pr.Prismatic)
	defer { free(p); free(m) }
	Setting :: struct { name: string, prove, explore: u8, plan: u32, horizon, extra: u8 }
	sets := [?]Setting{
		{"no trial period", 0, 40, 20000, 4, 1}, {"trial of 12", 12, 40, 20000, 4, 1}, {"trial of 20", 20, 40, 20000, 4, 1}, {"trial of 30", 30, 40, 20000, 4, 1}, {"trial of 38", 38, 40, 20000, 4, 1}, {"trial of 48", 48, 56, 20000, 4, 1},
		{"trial of 38, one step ahead only", 38, 40, 0, 1, 0}, {"no trial period, one step ahead only", 0, 40, 0, 1, 0}, {"trial of 38, planner work 4000", 38, 40, 4000, 4, 1}, {"trial of 38, planner looks 6 steps", 38, 40, 20000, 6, 2},
	}
	a: [len(sets)]Arm
	for s, i in sets {
		tot: Stats
		n := [3]u32{}
		t := time.tick_now()
		for w in 0..<210 {
			kind := w % 3
			pipe_make(p, E * 1_000_003 + 104 * 7919 + u64(w))
			p.c.prove, p.c.explore_max, p.c.plan_work, p.c.horizon, p.c.extra = s.prove, s.explore, s.plan, s.horizon, s.extra
			if pr.pr_init(m, &p.c, &W.bench) != .RESOLVED { continue }
			for e in 0..<8 { for step := 0; !pipe_step(p, m) && step < 400; step += 1 {}; pipe_change(p, m, kind if e == 1 else 0) }
			add_stats(&tot, p.seen)
			n[0] += m.n.exact_plans; n[1] += m.n.greedy_plans; n[2] += m.n.syntheses
		}
		a[i] = {name = s.name, result = tot.kept - 5 * tot.broke, work = tot.cost, note = fmt.tprintf("kept %d, broken %d, refused %d, outside the grammar %d; exact plans %d, one-step %d", tot.kept, tot.broke, tot.refusals, tot.why[.UNSUPPORTED], n[0], n[1])}
		clock(&a[i], t)
	}
	contest(b, "pipeline_settings", "210 worlds, 8 epochs, a third each with 0, 1, 2 strange laws", "kept minus 5 x broken contracts; work = cost of experiments", a[:])
}

tune_all :: proc(part: string) -> string {
	b := strings.builder_make()
	fmt.sbprintf(&b, "{{\"seed_block\": %d, \"contests\": {{", E)
	if part == "" || part == "methods" { tune_linear(&b); tune_search(&b); tune_dynamic(&b) }
	if part == "" || part == "pipeline" { tune_pipeline(&b) }
	strings.write_string(&b, "\n}}\n")
	return strings.to_string(b)
}
