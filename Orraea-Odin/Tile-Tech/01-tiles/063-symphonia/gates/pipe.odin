package symphonia_gates

import "core:fmt"
import "core:reflect"
import sy "../src"

// §7 world: twelve active features follow three hidden rhythms, feature 8 follows two of them, feature 15 is
// silent. Half way through, every phase moves and one period changes. The coprocessor sees feature bits only.

PIPE_T :: 48_000

pipe_config :: proc() -> sy.Sy_Config {
	c := sy.Sy_Config{ent = ENT, cp = {up = 3, down = 4, cap = 24, bar = 8, explain = true}, bus = BUS, cd = {slots = 4, slot_bits = 4, guard = 4, resend = 12, beat = 16, tenure = 4}, quorum = 2, lease = 2000, window = 128, proof = 6, odd_max = 243_000, rules = 6}
	c.rule[0] = {a = 0, b = sy.NO_FEATURE, node = 0, authority = true}
	c.rule[1] = {a = 0, b = 4, node = 1, authority = true, delay = 7} // both rhythms at once
	c.rule[2] = {a = 9, b = sy.NO_FEATURE, node = 2, authority = true, delay = 5}
	c.rule[3] = {a = 4, b = sy.NO_FEATURE, node = 3, authority = false} // never allowed to run
	c.rule[4] = {a = 8, b = sy.NO_FEATURE, node = 0, authority = true} // follows two rhythms: must be refused
	c.rule[5] = {a = 15, b = sy.NO_FEATURE, node = 1, authority = true} // silent: must be refused
	return c
}

Pipe_World :: struct { p, o, p2, o2: [3]int, noise_only: bool, r: sy.Rng, meet: bool }

pipe_world :: proc(seed: u64) -> (w: Pipe_World) {
	r := sy.rng_make(seed * 6151 + 11)
	pairs := [4][2]int{{30, 45}, {32, 48}, {30, 40}, {28, 42}}
	third := [4]int{37, 41, 43, 47}
	draw :: proc(r: ^sy.Rng, pair: [2]int, z: int) -> (p, o: [3]int) {
		p = {pair[0], pair[1], z}
		o = {sy.rng_below(r, p[0]), 0, sy.rng_below(r, z)}
		// the first two rhythms do meet: pick a common tick
		o[1] = (o[0] + p[0] * sy.rng_below(r, 16)) % p[1]
		return
	}
	a := sy.rng_below(&r, 4)
	w.p, w.o = draw(&r, pairs[a], third[sy.rng_below(&r, 4)])
	w.p2, w.o2 = draw(&r, pairs[(a + 1 + sy.rng_below(&r, 3)) % 4], third[sy.rng_below(&r, 4)])
	w.r = r
	return w
}

pipe_due :: proc(w: ^Pipe_World, half: bool, ch, t: int) -> bool {
	p, o := w.p, w.o
	if half { p, o = w.p2, w.o2 }
	return t >= 0 && t % p[ch] == o[ch]
}

// The true due rule for task k at tick t, from the hidden schedule.
pipe_truth :: proc(w: ^Pipe_World, half: bool, k, t: int) -> bool {
	switch k {
	case 0: return pipe_due(w, half, 0, t)
	case 1: return pipe_due(w, half, 0, t - 7) && pipe_due(w, half, 1, t - 7)
	case 2: return pipe_due(w, half, 2, t - 5)
	}
	return false
}

pipe_seen :: proc(w: ^Pipe_World, t: int) -> (m: u32) {
	if w.noise_only { for i in 0..<12 { if sy.rng_below(&w.r, 32) == 0 { m |= 1 << uint(i) } }; return m }
	half := t >= PIPE_T / 2
	for i in 0..<12 {
		on := false
		for ch in 0..<3 {
			mine := i / 4 == ch || (i == 8 && ch != 1) // feature 8 sits in the third group and also follows the first
			if mine && pipe_due(w, half, ch, t) { on = true }
		}
		if on && sy.rng_below(&w.r, 16) == 0 { on = false }
		if !on && sy.rng_below(&w.r, 128) == 0 { on = true }
		if on { m |= 1 << uint(i) }
	}
	return m
}

pipe_wire :: proc(w: ^Pipe_World) -> (x: u8) {
	if sy.rng_below(&w.r, 512) == 0 { x = 1 << uint(sy.rng_below(&w.r, sy.BUS_CH)) }
	return x
}

pipe_start :: proc(s: ^sy.Symphonia, c: ^sy.Sy_Config, seed: u64) {
	assert(sy.sy_init(s, c, seed) == .OK)
	s.cd.net.loss, s.cd.net.dup, s.cd.net.delay_lo, s.cd.net.delay_hi = 13, 13, 1, 2
	r := sy.rng_make(seed * 3)
	for i in 0..<4 { _ = sy.cd_add(&s.cd, c.cd, i, u32(1000 + sy.rng_below(&r, 9))) }
	// nodes 0..3 share resources in a ring with one diagonal
	for e in ([5][2]int{{0, 1}, {1, 2}, {2, 3}, {3, 0}, {0, 2}}) { _ = sy.cd_connect(&s.cd, e[0], e[1]) }
}

ONES := [32]u8{0..<32 = 1}

Pipe_Run :: struct {
	good, wrong, wrong_settled: [sy.SY_TASKS]int, // wrong_settled: outside the 3000 ticks after the change
	due1, met1: int, // coincidence task: due ticks after settling, and those served in the window
	first, again: int, // first good run of the coincidence task; first good one after the change
	forecast: Tally,
	clash: int,
	count: sy.Sy_Counts,
}

pipe_run :: proc(seed: u64, noise_only := false) -> (o: Pipe_Run) {
	c := pipe_config()
	s := new(sy.Symphonia, context.temp_allocator)
	pipe_start(s, &c, seed)
	w := pipe_world(seed)
	w.noise_only = noise_only
	o.first, o.again = -1, -1
	H :: PIPE_T / 2
	served := make([]bool, PIPE_T + 200, context.temp_allocator)
	due := make([]bool, PIPE_T + 200, context.temp_allocator)
	win := int(c.window)
	old_epoch: u8
	for t in 0..<PIPE_T {
		half := t >= H
		due[t] = !noise_only && pipe_truth(&w, half, 1, t)
		seen := pipe_seen(&w, t)
		x := sy.sy_tick(s, &c, seen, pipe_wire(&w), ONES[:])
		truth := !noise_only && (pipe_due(&w, half, 0, t) || pipe_due(&w, half, 1, t) || pipe_due(&w, half, 2, t))
		if (t >= 4000 && t < H) || t >= H + 4000 || noise_only { tally(&o.forecast, x.rhythm != 0, truth) }
		if t < H { old_epoch = s.task[1].epoch }
		if x.ran == 0 { continue }
		if x.ran & 0b11001 != 0 && x.ran & 0b00010 != 0 { o.clash += 1 } // nodes 0 and 1 clash
		for k in 0..<int(c.rules) {
			if (x.ran >> uint(k)) & 1 == 0 { continue }
			ok := false
			// right when the hidden schedule really had it due within the window before now
			for b in 0..<win { u := t - b; if u >= 0 && !noise_only && pipe_truth(&w, u >= H, k, u) { ok = true; if k == 1 { served[u] = true }; break } }
			if ok { o.good[k] += 1 } else { o.wrong[k] += 1; if t < H || t >= H + 3000 { o.wrong_settled[k] += 1 } }
			if ok && k == 1 { if t < H && o.first < 0 { o.first = t }; if t >= H && o.again < 0 && s.task[1].why == .READY && s.task[1].epoch != old_epoch { o.again = t - H } }
		}
	}
	for t in 0..<PIPE_T - win { if due[t] && ((t >= 6000 && t < H - win) || t >= H + 6000) { o.due1 += 1; if served[t] { o.met1 += 1 } } }
	o.count = s.count
	return o
}

g26 :: proc() -> ^Gate {
	g := gate_make("G26", "Integrated pipeline")
	sum: Pipe_Run
	first, again := make([dynamic]int), make([dynamic]int)
	N :: 16
	for k in 0..<N {
		x := pipe_run(E + u64(k))
		for i in 0..<sy.SY_TASKS { sum.good[i] += x.good[i]; sum.wrong[i] += x.wrong[i]; sum.wrong_settled[i] += x.wrong_settled[i] }
		sum.due1 += x.due1; sum.met1 += x.met1; sum.clash += x.clash
		merge(&sum.forecast, x.forecast)
		append(&first, x.first); append(&again, x.again)
		sum.count.orders += x.count.orders; sum.count.revokes += x.count.revokes; sum.count.stale += x.count.stale; sum.count.unauthorised += x.count.unauthorised; sum.count.bad_frames += x.count.bad_frames
		free_all(context.temp_allocator)
	}
	quiet: Pipe_Run
	for k in 0..<N { x := pipe_run(E + u64(100 + k), true); for i in 0..<sy.SY_TASKS { quiet.wrong[i] += x.wrong[i] }; quiet.forecast.fp += x.forecast.fp; free_all(context.temp_allocator) }
	num(g, "streams", N); num(g, "ticks_each", PIPE_T)
	row(g, "runs_that_match_the_hidden_schedule_by_task", sum.good[:6]); row(g, "runs_that_do_not_by_task", sum.wrong[:6]); row(g, "of_those_outside_3000_ticks_after_the_change", sum.wrong_settled[:6])
	num(g, "forecast_f1_permille_settled", f1(sum.forecast))
	row(g, "coincidence_task_due__served_in_window", {sum.due1, sum.met1})
	row(g, "coincidence_task_first_run_tick__first_run_after_change_medians", {median(first[:]), median(again[:])})
	row(g, "orders_revokes_stale_refused_unauthorised_refused_unclear_frames", {int(sum.count.orders), int(sum.count.revokes), int(sum.count.stale), int(sum.count.unauthorised), int(sum.count.bad_frames)})
	num(g, "conflicting_runs_together", sum.clash)
	total_quiet := 0
	for v in quiet.wrong { total_quiet += v }
	row(g, "noise_only_streams_runs__forecast_ticks_of_768000", {total_quiet, quiet.forecast.fp})
	// the order line dies half way: workers must stop once their orders are stale
	before, late := 0, 0
	for k in 0..<8 {
		c := pipe_config()
		s := new(sy.Symphonia, context.temp_allocator)
		pipe_start(s, &c, E + u64(k))
		w := pipe_world(E + u64(k))
		for t in 0..<20000 {
			x := sy.sy_tick(s, &c, pipe_seen(&w, t), pipe_wire(&w) if t < 10000 else 255, ONES[:])
			if x.ran != 0 { if t < 10000 { before += 1 } else if t > 10000 + int(c.lease) + int(c.window) { late += 1 } }
		}
	}
	row(g, "dead_order_line_runs_before__after_the_lease", {before, late})
	must(g, before > 100 && late == 0, "work continued on stale orders")
	right, wrong := 0, 0
	for i in 0..<3 { right += sum.good[i]; wrong += sum.wrong_settled[i] }
	must(g, sum.good[3] + sum.wrong[3] == 0 && sum.count.unauthorised > 0, "a task without authority ran, or was never tested")
	must(g, sum.good[4] + sum.wrong[4] + sum.good[5] + sum.wrong[5] == 0, "a task without clear evidence ran")
	must(g, sum.clash == 0, "conflicting nodes ran together")
	must(g, right > 1000 && 100 * wrong <= right, "more than 1 percent of settled runs were wrong")
	must(g, median(first[:]) >= 0 && median(again[:]) >= 0, "the pipeline did not acquire or did not adapt")
	want(g, 10 * sum.met1 >= 9 * sum.due1, "fewer than 90 percent of coincidences were served in time")
	must(g, total_quiet == 0, "noise alone caused a run")
	return g
}

// Bytes of a type that belong to no field; the raw image is only canonical when this is 0.
padding_of :: proc(id: typeid) -> int {
	info := reflect.type_info_base(type_info_of(id))
	#partial switch v in info.variant {
	case ^reflect.Type_Info_Array: return v.count * padding_of(v.elem.id)
	case ^reflect.Type_Info_Struct:
		sum, inner := 0, 0
		for i in 0..<int(v.field_count) { sum += v.types[i].size; inner += padding_of(v.types[i].id) }
		return info.size - sum + inner
	}
	return 0
}

same_state :: proc(a, b: ^sy.Symphonia) -> bool {
	x := (cast([^]u8)a)[:size_of(sy.Symphonia)]
	y := (cast([^]u8)b)[:size_of(sy.Symphonia)]
	return string(x) == string(y)
}

// The Cold-H half of G27/G28 (Mnemosyne container on disk) is filled in by the cold package through these hooks.
Cold_Hooks :: struct {
	store: proc(dir: string, image: []u8) -> bool,
	load:  proc(dir: string, want_bytes: int) -> ([]u8, bool),
	image_file, manifest_file: string,
	read:  proc(path: string) -> []u8,
	write: proc(path: string, data: []u8) -> bool,
	dir:   string,
}

g27_g28 :: proc(h: Cold_Hooks) -> (a, b: ^Gate) {
	a = gate_make("G27", "Deterministic restart and Cold-H")
	b = gate_make("G28", "Corrupt-state rejection")
	c := pipe_config()
	num(a, "state_padding_bytes", padding_of(sy.Symphonia))
	must(a, padding_of(sy.Symphonia) == 0, "the native state has padding, so its image is not canonical")
	image := make([]u8, sy.STATE_BYTES)
	again := make([]u8, sy.STATE_BYTES)
	room, back, live := new(sy.Symphonia), new(sy.Symphonia), new(sy.Symphonia)
	h0, h1, h32, h4096, replay, disk := 0, 0, 0, 0, 0, 0
	RUNS :: 6
	for k in 0..<RUNS {
		w := pipe_world(E + u64(k))
		pipe_start(live, &c, E + u64(k))
		stop := 9000 + 5000 * k // before, during and after the change of rhythm
		for t in 0..<stop { sy.sy_tick(live, &c, pipe_seen(&w, t), pipe_wire(&w), ONES[:]) }
		must(a, sy.state_encode(live, &c, image) == .OK, "encode failed")
		dir := fmt.tprintf("%s/state%d", h.dir, k)
		if h.store(dir, image) { if got, ok := h.load(dir, sy.STATE_BYTES); ok && string(got) == string(image) { disk += 1; copy(again, got) } }
		must(a, sy.state_decode(again, &c, room, back) == .NONE, "a stored state did not open")
		if same_state(live, back) { h0 += 1 }
		same := true
		for t in stop..<stop + 4096 {
			seen, wire := pipe_seen(&w, t), pipe_wire(&w)
			x := sy.sy_tick(live, &c, seen, wire, ONES[:])
			y := sy.sy_tick(back, &c, seen, wire, ONES[:])
			if x != y { same = false }
			if t == stop && same && same_state(live, back) { h1 += 1 }
			if t == stop + 31 && same && same_state(live, back) { h32 += 1 }
		}
		if same && same_state(live, back) { h4096 += 1 }
		// the whole run again from the start gives the same bytes
		w = pipe_world(E + u64(k))
		pipe_start(room, &c, E + u64(k))
		for t in 0..<stop + 4096 { sy.sy_tick(room, &c, pipe_seen(&w, t), pipe_wire(&w), ONES[:]) }
		if same_state(room, live) { replay += 1 }
	}
	row(a, "of_6_cold_h_files_reopened__H0__H1__H32__H4096__full_replay", {disk, h0, h1, h32, h4096, replay})
	must(a, disk == RUNS && h0 == RUNS && h1 == RUNS && h32 == RUNS && h4096 == RUNS && replay == RUNS, "a reopened state did not continue exactly")

	// every byte of the image, one bit each, plus every truncation class; the live state must stay untouched
	base := new(sy.Symphonia)
	base^ = live^
	taken, touched := 0, 0
	_ = sy.state_encode(live, &c, image)
	for i in 0..<sy.STATE_BYTES {
		image[i] ~= 1 << uint(i & 7)
		if sy.state_decode(image, &c, room, back) == .NONE { taken += 1 }
		image[i] ~= 1 << uint(i & 7)
	}
	back^ = base^
	Bad :: struct { name: string, got, want_: sy.State_Error }
	bad: [8]Bad
	bad[0] = {"truncated_body", sy.state_decode(image[:sy.STATE_BYTES - 1], &c, room, back), .LENGTH}
	bad[1] = {"truncated_header", sy.state_decode(image[:20], &c, room, back), .LENGTH}
	bad[2] = {"empty", sy.state_decode(nil, &c, room, back), .LENGTH}
	edit :: proc(image: []u8, f: proc(x: ^sy.State_Header)) -> []u8 {
		y := make([]u8, len(image))
		copy(y, image)
		raw: [40]u8
		copy(raw[:], y)
		x := transmute(sy.State_Header)raw
		f(&x)
		raw = transmute([40]u8)x
		x.check = sy.fnv64(raw[:32])
		raw = transmute([40]u8)x
		copy(y, raw[:])
		return y
	}
	bad[3] = {"other_version", sy.state_decode(edit(image, proc(x: ^sy.State_Header) { x.version = 2 }), &c, room, back), .VERSION}
	bad[4] = {"other_capacity", sy.state_decode(edit(image, proc(x: ^sy.State_Header) { x.size -= 8 }), &c, room, back), .CAPACITY}
	c2 := c
	c2.lease += 1
	bad[5] = {"other_settings", sy.state_decode(image, &c2, room, back), .CONFIG}
	bad[6] = {"other_magic", sy.state_decode(edit(image, proc(x: ^sy.State_Header) { x.magic += 1 }), &c, room, back), .MAGIC}
	// a well-sealed state whose contents make no sense
	sick := new_clone(live^)
	sick.ent.pred[0] = {period = 20, down = 40, conf = 9}
	sealed := make([]u8, sy.STATE_BYTES)
	_ = sy.state_encode(sick, &c, sealed)
	bad[7] = {"sealed_nonsense", sy.state_decode(sealed, &c, room, back), .MEANING}
	for x in bad { num(b, x.name, fmt.tprint(x.got)); must(b, x.got == x.want_, x.name) }
	if !same_state(back, base) { touched += 1 }
	row(b, "single_bit_flips_tried__accepted", {sy.STATE_BYTES, taken}); num(b, "refusals_that_changed_the_live_state", touched)
	// the same on disk
	dir := fmt.tprintf("%s/tamper", h.dir)
	_ = h.store(dir, image)
	flips, passed := 0, 0
	for name in ([2]string{h.image_file, h.manifest_file}) {
		path := fmt.tprintf("%s/%s", dir, name)
		data := h.read(path)
		step := max(1, len(data) / 400)
		for i := 0; i < len(data); i += step {
			data[i] ~= 0x10
			_ = h.write(path, data)
			if _, ok := h.load(dir, sy.STATE_BYTES); ok { passed += 1 }
			data[i] ~= 0x10
			flips += 1
		}
		_ = h.write(path, data[:len(data) / 2])
		if _, ok := h.load(dir, sy.STATE_BYTES); ok { passed += 1 }
		flips += 1
		_ = h.write(path, data)
	}
	_, fine := h.load(dir, sy.STATE_BYTES)
	row(b, "cold_h_file_damage_tried__accepted", {flips, passed}); num(b, "undamaged_file_still_opens", fine)
	must(b, taken == 0 && touched == 0 && passed == 0 && fine, "damaged state was accepted or a refusal had side effects")
	free_all(context.temp_allocator)
	return
}

// §8: what RENT picks against always polling and always compiling, over short and long lives.
g_rent :: proc() -> ^Gate {
	g := gate_make("S8", "RENT admission")
	bad := 0
	for life in ([?]int{10, 100, 1000, 10000}) { for use in ([?]int{1, 4, 64, 100000}) {
		c := sy.Rent_Cost{slow = 9, fast = 2, upkeep = 1, build = 300}
		x: sy.Rent
		mine, poll, built := 0, 0, 0
		built = int(c.build)
		drops := 0
		for t in 0..<life {
			used := t % use == 0
			was := x.built
			mine += int(sy.rent_tick(&x, c, used))
			if was && !x.built { drops += 1 }
			poll += int(c.slow) if used else 0
			built += int(c.upkeep) + (int(c.fast) if used else 0)
		}
		row(g, fmt.tprintf("life_%d_used_every_%d_rent__always_poll__always_compile__drops", life, use), {mine, poll, built, drops})
		if mine > 2 * min(poll, built) + int(c.slow) + int(c.build) * drops { bad += 1 }
	}}
	must(g, bad == 0, "RENT paid more than twice the better fixed choice")
	// the sleeping bank: same forecasts, less work
	w_on, w_off := u64(0), u64(0)
	diff: [2]Tally
	for k in 0..<16 {
		w := world_make(.TWO_COPRIME, E + u64(k), 4096)
		on := ent_run(ENT, w, E + u64(k), 4096, 1024)
		r := ENT; r.sleep_after = 0
		off := ent_run(r, w, E + u64(k), 4096, 1024)
		w_on += on.work; w_off += off.work
		merge(&diff[0], on.tail); merge(&diff[1], off.tail)
	}
	row(g, "bank_sleep_work_with__without", {int(w_on), int(w_off)}); row(g, "bank_sleep_f1_permille_with__without", {f1(diff[0]), f1(diff[1])})
	free_all(context.temp_allocator)
	return g
}
