package prismatic_gates

import "core:fmt"
import "core:mem"
import "core:strings"
import pr "../src"

tstr :: proc(a, b: string) -> string { return strings.concatenate({a, b}) }

Cold_Hooks :: struct {
	store: proc(dir: string, state: []u8) -> bool,
	load:  proc(dir: string, want: int) -> ([]u8, bool),
	image, manifest: string,
	read:  proc(path: string) -> []u8,
	write: proc(path: string, data: []u8) -> bool,
	dir:   string,
}

raw :: proc(m: ^pr.Prismatic) -> []u8 { return mem.byte_slice(m, size_of(m^)) }

g32_g33 :: proc(h: Cold_Hooks) -> (a, b: ^Gate) {
	a, b = gate_make("G32", "Cold-H H0/H1/H32 continuation"), gate_make("G33", "Corruption and atomic restoration")
	p, q := new(Pipe), new(Pipe)
	m, back, room := new(pr.Prismatic), new(pr.Prismatic), new(pr.Prismatic)
	defer { free(p); free(q); free(m); free(back); free(room) }
	image := make([]u8, pr.STATE_BYTES); defer delete(image)
	again := make([]u8, pr.STATE_BYTES); defer delete(again)
	// steps of the whole loop, epochs and environment changes included
	walk :: proc(p: ^Pipe, m: ^pr.Prismatic, n: int, epoch: ^int) { for _ in 0..<n { if pipe_step(p, m) { epoch^ += 1; pipe_change(p, m, 1 if epoch^ == 2 else 0) } } }
	points, stages, opened, h0, h1, h32, whole, cold, orders := 0, [6]int{}, 0, 0, 0, 0, 0, 0, 0
	for t in 0..<60 {
		pipe_make(p, E * 1_000_003 + 32 * 7919 + u64(t))
		_ = pr.pr_init(m, &p.c, &W.bench)
		e := 0
		walk(p, m, t * 3, &e)
		if t % 4 == 3 { _ = pr.pr_next(m, &p.c, &W.bench) } // with an order still open
		points += 1
		stages[0 if !m.ready else 1 if m.lost else 2 if m.novel else 3 if m.n.commits > 0 else 4] += 1
		if m.order.kind != .NONE { orders += 1 }
		_ = pr.state_encode(m, &p.c, image)
		mem.set(back, 0xA5, size_of(back^))
		if pr.state_decode(image, &p.c, room, back) != .NONE { continue }
		opened += 1
		if mem.compare(raw(m), raw(back)) == 0 { h0 += 1 }
		if t % 10 == 0 {
			dir := fmt.tprintf("%s/%d", h.dir, t)
			if h.store(dir, image) { if got, ok := h.load(dir, pr.STATE_BYTES); ok && mem.compare(got, image) == 0 { cold += 1 } }
		}
		q^ = p^
		e2 := e
		for n, i in ([3]int{1, 31, 168}) {
			walk(p, m, n, &e); walk(q, back, n, &e2)
			if mem.compare(raw(m), raw(back)) == 0 && p.w == q.w && p.seen == q.seen { if i == 0 { h1 += 1 } else if i == 1 { h32 += 1 } else { whole += 1 } }
		}
	}
	// the same history from the start gives the same bytes
	replays := 0
	for t in 0..<10 { digest: [2]u64; for &d in digest { pipe_make(p, E + u64(t)); mem.set(m, u8(t), size_of(m^)); _ = pr.pr_init(m, &p.c, &W.bench); e := 0; walk(p, m, 100, &e); _ = pr.state_encode(m, &p.c, image); d = pr.fnv64(image) }; if digest[0] == digest[1] { replays += 1 } }
	num(a, "save_points", points)
	num(a, "saved_during__calibration__mismatch__new_mechanism__after_commit__before", [5]int{stages[0], stages[1], stages[2], stages[3], stages[4]})
	num(a, "saved_with_an_order_open", orders)
	num(a, "reopened__same_bytes__same_after_1__after_32__after_200_steps", [5]int{opened, h0, h1, h32, whole})
	num(a, "cold_h_files_reopened__of_6", cold)
	num(a, "deterministic_replays__of_10", replays)
	must(a, opened == points && h0 == points && h1 == points && h32 == points && whole == points && cold == 6 && replays == 10, "a reopened state is not the same")
	must(a, stages[0] > 0 && stages[2] > 0 && stages[3] > 0 && orders > 0, "a stage was not saved")

	pipe_make(p, E * 1_000_003 + 33 * 7919)
	_ = pr.pr_init(m, &p.c, &W.bench)
	e := 0
	walk(p, m, 40, &e)
	_ = pr.state_encode(m, &p.c, image)
	r := seed(33)
	for &v in raw(back) { v = u8(pr.rng_u64(&r)) }
	before := pr.fnv64(raw(back))
	changed := 0
	try :: proc(image: []u8, c: ^pr.Pr_Config, room, back: ^pr.Prismatic, before: u64, changed: ^int) -> pr.State_Error { x := pr.state_decode(image, c, room, back); if x != .NONE && pr.fnv64(raw(back)) != before { changed^ += 1 }; return x }
	seal :: proc(image: []u8) { // new hashes over altered content, as a careless tool might write
		body := pr.fnv64(image[40:])
		for i in 0..<8 { image[24 + i] = u8(body >> uint(8 * i)) }
		head := pr.fnv64(image[:32])
		for i in 0..<8 { image[32 + i] = u8(head >> uint(8 * i)) }
	}
	Trial :: struct { name: string, want: pr.State_Error, got: pr.State_Error }
	trials := make([dynamic]Trial); defer delete(trials)
	append(&trials, Trial{"truncated_body", .LENGTH, try(image[:len(image) - 1], &p.c, room, back, before, &changed)})
	append(&trials, Trial{"truncated_header", .LENGTH, try(image[:39], &p.c, room, back, before, &changed)})
	append(&trials, Trial{"empty", .LENGTH, try(nil, &p.c, room, back, before, &changed)})
	at :: proc(again, image: []u8, i: int, v: u8) { copy(again, image); again[i] = v; seal(again) }
	at(again, image, 0, 1); append(&trials, Trial{"other_magic", .MAGIC, try(again, &p.c, room, back, before, &changed)})
	at(again, image, 8, 9); append(&trials, Trial{"other_version", .VERSION, try(again, &p.c, room, back, before, &changed)})
	at(again, image, 12, image[12] ~ 8); append(&trials, Trial{"other_capacity", .CAPACITY, try(again, &p.c, room, back, before, &changed)})
	other := p.c
	other.contract.limit += 1
	append(&trials, Trial{"other_settings", .CONFIG, try(image, &other, room, back, before, &changed)})
	bad := m^
	bad.models = 200
	_ = pr.state_encode(&bad, &p.c, again); append(&trials, Trial{"sealed_nonsense_count", .MEANING, try(again, &p.c, room, back, before, &changed)})
	bad = m^
	bad.cal.row[pr.low(bad.cal.pivots)] ~= bad.cal.pivots & (bad.cal.pivots - 1)
	_ = pr.state_encode(&bad, &p.c, again); append(&trials, Trial{"sealed_wrong_basis", .MEANING, try(again, &p.c, room, back, before, &changed)})
	bad = m^
	bad.cal.obs[0].parity ~= 1
	_ = pr.state_encode(&bad, &p.c, again); append(&trials, Trial{"sealed_altered_evidence", .MEANING, try(again, &p.c, room, back, before, &changed)})
	for t in trials { num(b, t.name, fmt.tprint(t.got)); must(b, t.got == t.want, fmt.aprintf("%s was answered with %v", t.name, t.got)) }
	taken, flips := 0, 0
	for i in 0..<len(image) { copy(again, image); again[i] ~= 1 << uint(pr.rng_below(&r, 8)); flips += 1; if try(again, &p.c, room, back, before, &changed) == .NONE { taken += 1 } }
	num(b, "one_flipped_bit_in_every_byte__tried__accepted", [2]int{flips, taken})
	num(b, "refusals_that_changed_the_live_state", changed)
	dir := fmt.tprintf("%s/damage", h.dir)
	_ = h.store(dir, image)
	files, tried := 0, 0
	for name in ([2]string{h.image, h.manifest}) {
		path := fmt.tprintf("%s/%s", dir, name)
		good := h.read(path)
		for k in 0..<250 {
			hurt := make([]u8, len(good)); defer delete(hurt)
			copy(hurt, good)
			i := pr.rng_below(&r, len(good))
			hurt[i] ~= u8(1 + pr.rng_below(&r, 255))
			_ = h.write(path, hurt[:len(hurt) if k % 10 != 0 else i])
			tried += 1
			if _, ok := h.load(dir, pr.STATE_BYTES); ok { files += 1 }
		}
		_ = h.write(path, good)
	}
	_, fine := h.load(dir, pr.STATE_BYTES)
	num(b, "cold_h_file_damage__tried__accepted", [2]int{tried, files})
	num(b, "undamaged_file_still_opens", fine)
	must(b, taken == 0 && changed == 0 && files == 0 && fine, "damage was accepted, or a refusal changed something")
	return
}

// Runs every in-program gate and returns the results as JSON. The remaining gates are decided by python/seal.py.
run_gates :: proc(h: Cold_Hooks, only: string) -> (text: string, failed: int) {
	all := make([dynamic]^Gate)
	Single :: struct { id: string, run: proc() -> ^Gate }
	for s in ([?]Single{{"G02", g02}, {"G03", g03}, {"G04", g04}, {"G05", g05}, {"G06", g06}, {"G07", g07}, {"G08", g08}, {"G09", g09}, {"G10", g10}, {"G11", g11}, {"G12", g12}, {"G13", g13}, {"G14", g14}, {"G15", g15}, {"G16", g16}, {"G17", g17}, {"G18", g18}, {"G19", g19}, {"G20", g20}, {"G21", g21}, {"G22", g22}, {"G23", g23}, {"G24", g24}, {"G25", g25}, {"G26", g26}, {"G27", g27}, {"G28", g28}, {"G29", g29}, {"G30", g30}, {"G31", g31}, {"S8", rent}}) {
		if only == "" || strings.contains(only, s.id) { append(&all, s.run()); show(all[len(all) - 1]) }
	}
	if only == "" || strings.contains(only, "G32") || strings.contains(only, "G33") { a, b := g32_g33(h); append(&all, a, b); show(a); show(b) }
	b := strings.builder_make()
	fmt.sbprintf(&b, "{{\"evaluation_seed_block\": %d, \"gates\": [", E)
	for g, i in all {
		if g.verdict == .FAIL { failed += 1 }
		fmt.sbprintf(&b, "%s\n {{\"gate\": %q, \"name\": %q, \"verdict\": \"%v\",\n  \"notes\": [", "" if i == 0 else ",", g.id, g.name, g.verdict)
		for w, j in g.why { fmt.sbprintf(&b, "%s%q", "" if j == 0 else ", ", w) }
		fmt.sbprintf(&b, "],\n  \"measured\": {{\n   %s}}}}", strings.to_string(g.body))
	}
	fmt.sbprint(&b, "\n]}\n")
	return strings.to_string(b), failed
}

show :: proc(g: ^Gate) {
	fmt.eprintf("%s %v %s\n", g.id, g.verdict, g.name)
	for w in g.why { fmt.eprintf("     ! %s\n", w) }
}
