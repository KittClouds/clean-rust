package prismatic_gates

import "core:fmt"
import "core:strings"
import "core:time"
import pr "../src"

// Native times: each body runs in batches; the figures are the smallest and the middle of 31 batches, in
// picoseconds per item. Kept apart from the gate results, which hold no clock readings.

sink: u64

bench :: proc(b: ^strings.Builder, name: string, items, calls: int, body: proc(n: int)) {
	t: [31]int
	body(calls)
	for &v in t { a := time.tick_now(); body(calls); v = int(time.duration_nanoseconds(time.tick_since(a))) }
	for i in 1..<len(t) { x := t[i]; j := i; for j > 0 && t[j - 1] > x { t[j] = t[j - 1]; j -= 1 }; t[j] = x }
	per := calls * items
	fmt.sbprintf(b, ",\n  %q: [%d, %d]", name, t[0] * 1000 / per, t[len(t) / 2] * 1000 / per)
}

tb: struct {
	obs: [64]pr.Obs, o, o2, noisy: pr.Observer, support: u64,
	open8, open16: pr.Observer, menu40, menu60, menu18: []pr.Probe,
	prog: pr.Program, x, y: pr.Machine, name: u8,
	label: [8]u8, tests: [8]pr.World_Test,
	ms: [5]pr.Machine, belief, belief2: pr.Belief, weather: pr.Weather, layers: pr.Layers, deed: pr.Deed, contract: pr.Contract,
	now: [pr.MODELS]u64, exps: [5]pr.Experiment, start: u64,
	hist: pr.History, trace: pr.Trace,
	p: Pipe, m, room, back: pr.Prismatic, epoch: int, image: []u8,
}

timing :: proc() -> string {
	b := strings.builder_make()
	fmt.sbprint(&b, "{\"unit\": \"picoseconds per item [fastest batch, median batch] of 31\"")
	r := seed(105)
	for &x, i in tb.obs { x = {mask = pick_bits(&r, 48), domain = u8(i)} }
	bench(&b, "observe_per_reading_48_unknowns", 64, 200, proc(n: int) { for _ in 0..<n { _ = pr.observer_init(&tb.o, 48); for x in tb.obs { _, _ = pr.observe(&tb.o, x) }; sink += tb.o.value } })
	bench(&b, "target_query_with_certificate", 1, 100000, proc(n: int) { q := tb.obs[1].mask ~ tb.obs[9].mask; for i in 0..<n { d := pr.target_query(&tb.o, q ~ tb.obs[i & 63].mask); sink += d.support } })
	tb.support = pr.target_query(&tb.o, tb.obs[1].mask).support
	bench(&b, "verify_support_against_records", 1, 100000, proc(n: int) { for _ in 0..<n { if pr.verify_support(&tb.o, tb.obs[1].mask, tb.support, 0) { sink += 1 } } })
	bench(&b, "retire_one_reading_and_add_it_again", 1, 2000, proc(n: int) { for i in 0..<n { tb.o2 = tb.o; _ = pr.observer_retire(&tb.o2, i & 63, .RETIRED); sink += tb.o2.pivots } })
	bench(&b, "rebuild_64_readings", 1, 2000, proc(n: int) { for _ in 0..<n { pr.observer_rebuild(&tb.o2); sink += tb.o2.pivots } })
	tb.noisy, _, _ = noisy_observer(&r, 20, 44, 1, 2)
	bench(&b, "decode_2_faults_44_readings_table_kept", 1, 5000, proc(n: int) { for i in 0..<n { v := pr.aegis_decide(&tb.noisy, u64(i & 0xFFFF) + 1, 2, &W.fault, 1 << 24); sink += u64(v.value) } })
	bench(&b, "decode_2_faults_44_readings_table_built", 1, 1000, proc(n: int) { for i in 0..<n { W.fault.ready = false; v := pr.aegis_decide(&tb.noisy, u64(i & 0xFFFF) + 1, 2, &W.fault, 1 << 24); sink += u64(v.value) } })
	bench(&b, "distance_of_a_decision_up_to_3", 1, 200, proc(n: int) { for i in 0..<n { d := pr.distance_bound(&tb.noisy, u64(i & 0xFFFF) + 1, 3, &W.fault, 1 << 24); sink += u64(d.low) } })
	tb.open8, _ = random_observer(&r, 8, 0); tb.open16, _ = random_observer(&r, 16, 0)
	tb.menu40, tb.menu60, tb.menu18 = random_menu(&r, 8, 40), random_menu(&r, 16, 60), random_menu(&r, 5, 18)
	bench(&b, "cheapest_probe_set_8_open_bits_40_probes", 1, 500, proc(n: int) { for i in 0..<n { p := pr.budget_plan(&tb.open8, u64(i & 254) + 1, tb.menu40, 1 << 40, &W.plan, 1 << 26); sink += p.cost } })
	bench(&b, "cheapest_probe_set_16_open_bits_60_probes", 1, 2, proc(n: int) { for i in 0..<n { p := pr.budget_plan(&tb.open16, u64(i & 254) + 1, tb.menu60, 1 << 40, &W.plan, 1 << 26); sink += p.cost } })
	_ = pr.observer_init(&tb.o2, 5)
	_ = pr.fort_linear(&W.fort, &tb.o2, {0b10110}, tb.menu18, 1)
	bench(&b, "fortify_greedy_with_repair", 1, 1000, proc(n: int) { for _ in 0..<n { sink += pr.fort_greedy(&W.fort).cost } })
	bench(&b, "fortify_exact_18_probes", 1, 100, proc(n: int) { for _ in 0..<n { sink += pr.fort_exact(&W.fort, 1 << 26).cost } })
	tb.prog = program_make(&r, .MUX, 12)
	_ = pr.program_table(&tb.prog, &W.f)
	_ = pr.pop_init(&W.s, 12, true)
	bench(&b, "nonlinear_decision_until_two_states_disagree", 1, 10000, proc(n: int) { for i in 0..<n { d := pr.decide(&W.s, &W.f); sink += d.u + u64(i) } })
	bench(&b, "population_update_4096_states", 1, 10000, proc(n: int) { for i in 0..<n { pr.pop_observe(&W.s, u64(i & 1), 0); sink += W.s.w[0] } })
	_ = pr.pop_init(&W.s, 8, true)
	tb.prog = program_make(&r, .MUX, 8)
	_ = pr.program_table(&tb.prog, &W.f)
	bench(&b, "design_best_probe_8_bits", 1, 500, proc(n: int) { rig := pr.Rig{reach = 255, granted = 255, base = 2, per = 1, weight = 8}; for _ in 0..<n { i, _ := pr.genesis_best(&W.s, &W.f, rig, .GLOBAL, 0, 0, &W.wave); sink += i.mask } })
	bench(&b, "distinction_set_8_bits", 1, 500, proc(n: int) { for _ in 0..<n { sink += u64(pr.distinctions(&W.s, &W.f, &W.d)) } })
	tb.x = machine_random(&r, 24, 3, 2)
	name: [64]u8
	tb.y, name = machine_alias(&r, &tb.x, 6)
	tb.name = name[0]
	bench(&b, "equivalence_by_product_search_24_against_30_states", 1, 2000, proc(n: int) { for _ in 0..<n { e := pr.separate(&tb.x, &tb.y, 1, pr.bit(int(tb.name)), &W.cmp, 1 << 30); sink += u64(e.work) } })
	bench(&b, "equivalence_by_refinement_24_against_30_states", 1, 200, proc(n: int) { c: pr.Classes; for _ in 0..<n { _ = pr.refine(&tb.x, &tb.y, &c); sink += u64(c.count) } })
	for &l, i in tb.label { l = u8(i) }
	for &t in tb.tests { t.cost = u32(1 + pr.rng_below(&r, 6)); for i in 0..<8 { t.reads[i] = u8(pr.rng_below(&r, 3)) } }
	bench(&b, "adaptive_plan_8_worlds_8_tests", 1, 100, proc(n: int) { for _ in 0..<n { w, _ := pr.static_exact(tb.label[:], tb.tests[:], &W.stat); sink += u64(w) } })
	for &m, i in tb.ms { m = machine_laws(&r); if i < 3 { tb.now[i] = 0x0F0F } }
	tb.weather = {faults = 1, shifts = 1, patterns = 2, breakable = 1}
	tb.weather.pattern[0], tb.weather.pattern[1] = 3, 8
	pr.belief_prior(&tb.belief, tb.ms[:], 31, 0xFFFF)
	_ = pr.belief_read(&tb.belief, tb.ms[:], &tb.weather, 5, 1, 1)
	bench(&b, "belief_after_a_probe_5_mechanisms", 1, 2000, proc(n: int) { for _ in 0..<n { tb.belief2 = tb.belief; sink += u64(pr.belief_read(&tb.belief2, tb.ms[:], &tb.weather, 6, 1, 1)) } })
	bench(&b, "belief_after_an_action_5_mechanisms", 1, 2000, proc(n: int) { for _ in 0..<n { tb.belief2 = tb.belief; sink += u64(pr.belief_act(&tb.belief2, tb.ms[:], &tb.weather, 1, 1, 3)) } })
	tb.layers = pr.belief_layers(&tb.belief)
	tb.deed = deed_random(&r, 3, 3)
	tb.contract = {goal = 0xFFFF, limit = 6}
	bench(&b, "judge_a_deed_5_mechanisms", 1, 2000, proc(n: int) { for _ in 0..<n { j := pr.judge(tb.ms[:], tb.layers, tb.deed, tb.contract, &tb.weather); sink += u64(j.work) } })
	for &e, k in tb.exps { e = {cost = u32(1 + k), act = u8(k) if k < 3 else pr.NO_READING, mask = 0 if k < 3 else u64(k * 3), flags = pr.EXP_AUTHORIZED | pr.EXP_AVAILABLE} }
	tb.start, _ = pr.lab_build(&W.lab, tb.ms[:3], tb.now, tb.exps[:], 0, false)
	for a in 0..<W.lab.count { W.lab.label[a] = W.lab.state[a] & 1 }
	bench(&b, "experiment_plan_3_steps_24_worlds", 1, 20, proc(n: int) { for _ in 0..<n { W.lab.filled = 0; for &k in W.lab.left { k = 255 }; v, _, _ := pr.lab_plan(&W.lab, tb.start, 3, 0, 20000); sink += u64(v) } })
	bench(&b, "circuit_space_5_inputs_3_gates", 1, 2, proc(n: int) { for _ in 0..<n { _ = pr.circuit_space(&W.space, 5, 3, 1 << 40); sink += u64(W.space.count) } })
	bench(&b, "best_question_among_2657_circuits", 1, 50, proc(n: int) { for i in 0..<n { f := pr.circuit_fit(&W.space, 5, u64(i) & 5); sink += u64(f.ask) } })
	tb.trace = {inputs = 2, outputs = 2}
	{ m := machine_random(&r, 3, 2, 2); s := 0; for i in 0..<20 { u := u8(pr.rng_below(&r, 2)); tb.trace.act[i], tb.trace.out[i] = u, m.out[u][s]; s = int(m.next[u][s]); tb.trace.count += 1 } }
	bench(&b, "smallest_machine_behind_20_steps", 1, 20, proc(n: int) { for _ in 0..<n { f := pr.machine_fit(&W.mach, &tb.trace, 3, 0, 1 << 22); sink += u64(f.found) } })
	{ m := tb.ms[0]; pr.law_table({0, 1, .ADD, 3, 5, 1}, 4, &m); s := 6; for _ in 0..<20 { u := pr.rng_below(&r, 3); pr.history_add(&tb.hist, {act = u8(u), value = m.out[u][s], instrument = 3}); s = int(m.next[u][s]) } }
	bench(&b, "search_all_single_law_changes_over_20_steps", 1, 1, proc(n: int) { w := tb.weather; w.shifts = 0; for _ in 0..<n { k, _ := pr.edits_fit(&W.bench.edits, tb.ms[:], 4, &w, &tb.hist, max(u64), 1 << 26); sink += u64(k) } })
	pipe_make(&tb.p, 7); _ = pr.pr_init(&tb.m, &tb.p.c, &W.bench)
	bench(&b, "whole_loop_per_order_known_mechanisms", 1, 200, proc(n: int) { for _ in 0..<n { if pipe_step(&tb.p, &tb.m) { pipe_change(&tb.p, &tb.m, 0) } }; sink += u64(tb.m.n.work) })
	tb.image = make([]u8, pr.STATE_BYTES)
	bench(&b, "state_encode", 1, 50, proc(n: int) { for _ in 0..<n { if pr.state_encode(&tb.m, &tb.p.c, tb.image) { sink += 1 } } })
	bench(&b, "state_decode_checked", 1, 50, proc(n: int) { for _ in 0..<n { sink += u64(pr.state_decode(tb.image, &tb.p.c, &tb.room, &tb.back)) } })
	fmt.sbprint(&b, ",\n  \"bytes\": {")
	first := true
	part :: proc(b: ^strings.Builder, first: ^bool, k: string, v: int) { fmt.sbprintf(b, "%s\n    %q: %d", "" if first^ else ",", k, v); first^ = false }
	o: pr.Observer
	part(&b, &first, "saved__whole_state", size_of(pr.Prismatic)); part(&b, &first, "saved__header", size_of(pr.State_Header))
	part(&b, &first, "saved__observation_records", size_of(o.obs)); part(&b, &first, "saved__provenance", size_of(o.from) + size_of(o.check)); part(&b, &first, "saved__basis", size_of(o.row) + size_of(o.pivots) + size_of(o.value))
	part(&b, &first, "saved__candidate_states", size_of(pr.Belief)); part(&b, &first, "saved__candidate_mechanisms", size_of(tb.m.model)); part(&b, &first, "saved__history", size_of(pr.History))
	part(&b, &first, "saved__open_order", size_of(pr.Order)); part(&b, &first, "saved__counters", size_of(pr.Counters)); part(&b, &first, "saved__calibration_inputs", size_of(tb.m.anchor))
	part(&b, &first, "settings", size_of(pr.Pr_Config)); part(&b, &first, "instrument_descriptor_probe", size_of(pr.Probe)); part(&b, &first, "instrument_descriptor_rig", size_of(pr.Rig)); part(&b, &first, "instrument_descriptor_made", size_of(pr.Instrument))
	part(&b, &first, "scratch__fault_patterns", size_of(pr.Fault_Scratch)); part(&b, &first, "scratch__fault_protection", size_of(pr.Fort)); part(&b, &first, "scratch__acquisition_plan", size_of(pr.Plan_Scratch))
	part(&b, &first, "scratch__population_16_bits", size_of(pr.Population)); part(&b, &first, "scratch__population_with_wrong_readings", size_of(pr.Cloud)); part(&b, &first, "scratch__decision_diagram", size_of(pr.Bdd)); part(&b, &first, "scratch__probe_design", size_of(pr.Wave))
	part(&b, &first, "scratch__compare_machines", size_of(pr.Compare)); part(&b, &first, "scratch__adaptive_plan", size_of(pr.Static_Scratch)); part(&b, &first, "scratch__experiment_plan", size_of(pr.Lab))
	part(&b, &first, "scratch__circuit_synthesis", size_of(pr.Circuit_Space)); part(&b, &first, "scratch__machine_synthesis", size_of(pr.Machine_Search)); part(&b, &first, "scratch__law_search", size_of(pr.Edit_Search)); part(&b, &first, "scratch__whole_loop", size_of(pr.Bench))
	part(&b, &first, "one_mechanism", size_of(pr.Machine)); part(&b, &first, "one_verdict", size_of(pr.Verdict)); part(&b, &first, "one_judgment", size_of(pr.Judgment))
	fmt.sbprintf(&b, "\n  }},\n  \"sink\": %d\n}}\n", sink & 1)
	return strings.to_string(b)
}
