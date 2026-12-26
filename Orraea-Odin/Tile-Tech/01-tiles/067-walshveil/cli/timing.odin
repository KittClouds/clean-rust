package main

import gates "../gates"
import wv "../src"
import "core:fmt"
import "core:os"
import "core:simd"
import "core:slice"
import "core:strings"
import "core:time"

// The tournament. Tuning and final runs draw different inputs; the winners were fixed after the tuning run.

BATCHES :: 31

Bench :: struct {
	b:       strings.Builder,
	seen:    u64, // results are folded in here so that no work is optimized away
	count:   int,
	refused: bool, // some timed run was refused, so its time means nothing
	rng:     gates.Rng,
	p:       wv.Wv_Partition,
	s:       wv.Wv_Label_Schedule,
	dense:   gates.Dense_Op,
	op:      wv.Wv_Operator,
	x:       []i64,
	w:       gates.Desk,
	rows:    []i64,
	copy:    []i64,
	out:     []i64,
	deltas:  []u16,
	graph:   wv.Wv_Graph,
	color:   wv.Wv_Coloring,
	colored: wv.Wv_Label_Schedule,
	sparse:  gates.Sparse_Op,
	ws:      ^wv.Wv_Workspace,
	neg:     wv.Block_Set,
	tile:    int,
	frame:   wv.Wv_Epoch_Slot,
	table:   [256]u8,
	audit:   wv.Wv_Audit_State,
	spin:    int, // extra work inside the expensive operator
}

// Median time of one call of f, in picoseconds.
measure :: proc(q: ^Bench, name: string, f: proc(q: ^Bench)) -> int {
	f(q)
	start := time.tick_now()
	f(q)
	once := max(int(time.duration_nanoseconds(time.tick_since(start))), 1)
	reps := clamp(150_000 / once, 1, 100_000)
	took: [BATCHES]int
	for &t in took {
		start = time.tick_now()
		for _ in 0 ..< reps { f(q) }
		t = int(time.duration_nanoseconds(time.tick_since(start))) * 1000 / reps
	}
	slice.sort(took[:])
	record(q, name, took[BATCHES / 2])
	return took[BATCHES / 2]
}

record :: proc(q: ^Bench, name: string, value: int) {
	fmt.sbprintf(&q.b, "%s \"%s\": %d", ",\n" if q.count != 0 else "", name, value)
	q.count += 1
}

setup_dense :: proc(q: ^Bench, k, width: int, kind := gates.Dense_Kind.PLAIN) {
	d := k * width
	wv.partition_even(&q.p, k, width)
	wv.labels_make(&q.s, .STANDARD, k)
	q.dense = {kind = kind, a = gates.random_matrix(&q.rng, d, 8), d = d, epoch = 5}
	q.op = gates.dense_operator(&q.dense)
	q.x = gates.random_vector(&q.rng, d, 9)
	q.w = gates.desk(d)
	q.rows, q.copy = make([]i64, d << q.s.m), make([]i64, d << q.s.m)
	for &v in q.copy { v = gates.rng_range(&q.rng, -9000, 9000) }
	copy(q.rows, q.copy)
	q.ws = gates.workspace(d, k)
	q.neg = wv.negated_blocks(&q.s, u32(1 << q.s.m - 1))
}

// Does as little as a call can: the operator of the cheapest kind.
free_eval :: proc "contextless" (ctx: rawptr, x, y: []i64) -> bool {
	copy(y, x)
	return true
}

spin_eval :: proc "contextless" (ctx: rawptr, x, y: []i64) -> bool {
	q := cast(^Bench)ctx
	h := u64(x[0])
	for _ in 0 ..< q.spin { h = wv.mix64(h) }
	q.seen ~= h
	return gates.sparse_eval(&q.sparse, x, y)
}

spin_epoch :: proc "contextless" (ctx: rawptr) -> u64 { return 5 }

run_stream :: proc(q: ^Bench, s: ^wv.Wv_Label_Schedule, keep: []i64) {
	st: wv.Wv_Stream
	t: wv.Wv_Thread
	wv.stream_begin(&st, &q.op, &q.p, s, q.x, q.w.acc, q.w.sx, q.w.y, keep, 0)
	wv.stream_run(&st, max(u32))
	r := wv.stream_finish(&st, true, &t)
	q.seen ~= r.payload_digest
	q.refused ||= r.status >= .REFUSED_GRAPH_MISMATCH
}

timing :: proc(dir: string, seed: u64) -> int {
	q := new(Bench)
	q.rng.state = seed ~ 0xbe7c4
	q.b = strings.builder_make()
	strings.write_string(&q.b, "{\n")

	// --- parity of a masked label ---
	for &v, i in q.table { v = u8(wv.parity(u32(i))) }
	q.rows = gates.random_vector(&q.rng, 1024, 4000)
	measure(q, "sign_1024_popcount", proc(q: ^Bench) { n := u32(0); for v in q.rows { n += wv.parity(u32(v) & 0x1fff) }; q.seen += u64(n) })
	measure(q, "sign_1024_folding", proc(q: ^Bench) {
		n := u32(0)
		for v in q.rows { x := u32(v) & 0x1fff; x ~= x >> 8; x ~= x >> 4; x ~= x >> 2; x ~= x >> 1; n += x & 1 }
		q.seen += u64(n)
	})
	measure(q, "sign_1024_table", proc(q: ^Bench) { n := u32(0); for v in q.rows { x := u32(v) & 0x1fff; n += u32(q.table[x & 255] ~ q.table[x >> 8]) }; q.seen += u64(n) })
	wv.labels_make(&q.s, .STANDARD, 256)
	measure(q, "signs_all_probes_256_step", proc(q: ^Bench) { n: wv.Block_Set; for z in u32(1) ..< 256 { wv.negated_step(&q.s, &n, z); q.seen += n[1] } })
	measure(q, "signs_all_probes_256_rebuilt", proc(q: ^Bench) { for z in u32(1) ..< 256 { q.seen += wv.negated_blocks(&q.s, z)[1] } })

	// --- modulation ---
	setup_dense(q, 32, 16)
	measure(q, "modulate_512_mask", proc(q: ^Bench) { wv.modulate(&q.p, q.neg, q.x, q.w.sx); q.seen += u64(q.w.sx[7]) })
	measure(q, "modulate_512_branch_per_number", proc(q: ^Bench) {
		for i in 0 ..< q.p.k { for j in q.p.start[i] ..< q.p.start[i + 1] { q.w.sx[j] = -q.x[j] if wv.set_has(q.neg, i) else q.x[j] } }
		q.seen += u64(q.w.sx[7])
	})
	measure(q, "modulate_512_explicit_simd", proc(q: ^Bench) {
		for i in 0 ..< q.p.k {
			m := simd.i64x4(-i64(q.neg[i >> 6] >> uint(i & 63) & 1))
			for j := int(q.p.start[i]); j < int(q.p.start[i + 1]); j += 4 {
				v := simd.from_slice(simd.i64x4, q.x[j:][:4])
				a := simd.to_array(simd.sub(simd.bit_xor(v, m), m))
				copy(q.w.sx[j:][:4], a[:])
			}
		}
		q.seen += u64(q.w.sx[7])
	})
	accumulate_ps := measure(q, "one_probe_512_around_the_call", proc(q: ^Bench) {
		wv.modulate(&q.p, q.neg, q.x, q.w.sx)
		q.seen += u64(wv.bits_of_all(q.w.sx)) + u64(wv.energy(q.w.sx))
		wv.accumulate(&q.p, q.neg, q.w.sx, q.w.acc)
	})
	record(q, "per_number_around_the_call", accumulate_ps / 512)

	// --- one zero channel: running sum against stored answers ---
	q.op.eval = free_eval
	measure(q, "zero_channel_32x512_running", proc(q: ^Bench) { run_stream(q, &q.s, nil) })
	measure(q, "zero_channel_32x512_stored_then_transformed", proc(q: ^Bench) { run_stream(q, &q.s, q.rows); wv.spectral_forward(q.rows, 512, 5); q.seen += u64(q.rows[3]) })

	// --- transforms; each arm includes one copy of the input ---
	for shape in ([4][2]int{{16, 8}, {64, 4}, {64, 16}, {256, 8}}) {
		setup_dense(q, shape[0], shape[1])
		tag := fmt.tprintf("fwht_%dx%d", shape[0], shape[0] * shape[1])
		measure(q, fmt.tprintf("%s_copy_only", tag), proc(q: ^Bench) { copy(q.rows, q.copy); q.seen += u64(q.rows[1]) })
		measure(q, fmt.tprintf("%s_columns_turned", tag), proc(q: ^Bench) {
			n := 1 << q.s.m
			wv.transpose(q.copy, q.rows, n, len(q.x))
			for j in 0 ..< len(q.x) { wv.fwht_column(q.rows[j * n:][:n]) }
			q.seen += u64(q.rows[1])
		})
		for tile in ([4]int{8, 64, 256, 1 << 20}) {
			q.tile = tile
			name := "all" if tile > 4096 else fmt.tprint(tile)
			measure(q, fmt.tprintf("%s_rows_radix2_tile_%s", tag, name), proc(q: ^Bench) { copy(q.rows, q.copy); wv.fwht_rows(q.rows, len(q.x), q.s.m, q.tile); q.seen += u64(q.rows[1]) })
			t := measure(q, fmt.tprintf("%s_rows_radix4_tile_%s", tag, name), proc(q: ^Bench) { copy(q.rows, q.copy); wv.fwht_rows4(q.rows, len(q.x), q.s.m, q.tile); q.seen += u64(q.rows[1]) })
			if tile == wv.FWHT_TILE { record(q, fmt.tprintf("%s_per_number_and_stage", tag), t / (len(q.rows) * int(q.s.m))) }
		}
	}

	// --- a few channels against all ---
	setup_dense(q, 64, 4)
	q.out = make([]i64, 256 * 64)
	for n in ([5]int{1, 2, 4, 8, 16}) {
		q.deltas = make([]u16, n)
		for &v in q.deltas { v = u16(gates.rng_below(&q.rng, 64)) }
		t := measure(q, fmt.tprintf("select_%d_of_64_dim_256", n), proc(q: ^Bench) { for z in 0 ..< 64 { wv.select_add(q.deltas, u32(z), q.copy[z * 256:][:256], q.out[:len(q.deltas) * 256]) }; q.seen += u64(q.out[1]) })
		if n == 4 { record(q, "select_per_number_and_channel", t / (4 * 64 * 256)) }
	}
	for low in ([3]uint{0, 2, 4}) {
		q.tile = int(low)
		measure(q, fmt.tprintf("fold_first_%d_of_64_dim_256", 1 << low), proc(q: ^Bench) {
			for z in 0 ..< 64 { wv.fold_add(uint(q.tile), u32(z), q.copy[z * 256:][:256], q.out[:256 << uint(q.tile)]) }
			wv.fold_finish(q.out[:256 << uint(q.tile)], 256, uint(q.tile), 6)
			for &v in q.out[:256 << uint(q.tile)] { v = 0 }
		})
	}
	mask_ps := measure(q, "direct_mask_64x4", proc(q: ^Bench) { wv.direct_mask(q.dense.a, &q.p, q.x, q.w.out); q.seen += u64(q.w.out[3]) })
	setup_dense(q, 4, 64)
	wide_ps := measure(q, "direct_mask_4x64", proc(q: ^Bench) { wv.direct_mask(q.dense.a, &q.p, q.x, q.w.out); q.seen += u64(q.w.out[3]) })
	per_entry := (wide_ps - mask_ps) / (256 * 60)
	record(q, "mask_per_entry", per_entry)
	record(q, "mask_per_row", mask_ps / 256 - 4 * per_entry)

	// --- gain routes on a norm-coupled operator ---
	setup_dense(q, 16, 8, .RMS)
	measure(q, "rms_16x8_one_call", proc(q: ^Bench) { gates.dense_eval(&q.dense, q.x, q.w.y); q.seen += u64(q.w.y[2]) })
	measure(q, "rms_16x8_walsh", proc(q: ^Bench) { run_stream(q, &q.s, nil) })
	measure(q, "rms_16x8_paired_signs", proc(q: ^Bench) { wv.paired_sign(&q.op, &q.p, q.x, q.w.out, q.w.sx, q.w.y); q.seen += u64(q.w.out[2]) })
	measure(q, "rms_16x8_isolated_and_rescaled", proc(q: ^Bench) { wv.gain_corrected_isolate(&q.op, &q.p, q.x, q.w.out, q.w.sx, q.w.y); q.seen += u64(q.w.out[2]) })

	// --- colouring ---
	for n in ([3]int{64, 128, 256}) {
		q.graph = gates.random_graph(&q.rng, n, 600 / n)
		for method in wv.Color_Method {
			q.tile = int(method)
			measure(q, fmt.tprintf("color_%d_%v", n, method), proc(q: ^Bench) { wv.graph_color(&q.graph, wv.Color_Method(q.tile), &q.color); q.seen += u64(q.color.colors) })
			record(q, fmt.tprintf("color_%d_%v_colors", n, method), q.color.colors)
		}
		measure(q, fmt.tprintf("color_%d_recolored", n), proc(q: ^Bench) { wv.graph_color(&q.graph, .DSATUR, &q.color); wv.color_recolor(&q.graph, &q.color); q.seen += u64(q.color.colors) })
		record(q, fmt.tprintf("color_%d_recolored_colors", n), q.color.colors)
	}

	// --- king's graph, 64 blocks of 4: routes at three operator prices ---
	q.graph = gates.king_graph(8)
	wv.graph_color(&q.graph, .DSATUR, &q.color)
	wv.schedule_from_coloring(&q.graph, &q.color, &q.colored)
	setup_dense(q, 64, 4)
	for &v in q.x { if v == 0 { v = 1 } }
	q.sparse = {edges = gates.graph_edges(&q.rng, &q.graph, 4), width = 4, d = 256, epoch = 5}
	q.op = {ctx = q, contract = {revision = 1, dim = 256, caps = {.LINEAR, .STATELESS, .ZEROED_BLOCKS_OK}, in_bits = 20, out_bits = 40}, eval = spin_eval, epoch = spin_epoch}
	truth := gates.diagonal_truth(q.sparse.edges, 4, 256, q.x)
	worst, sum_fixed, sum_adaptive := 0, [4]int{}, 0
	for spin, level in ([3]int{0, 20_000, 200_000}) {
		q.spin = spin
		tag := ([3]string{"cheap", "middling", "expensive"})
		name := tag[level]
		q.op.contract.call_cost_ps = u64(measure(q, fmt.tprintf("king_%s_one_call", name), proc(q: ^Bench) { spin_eval(q, q.x, q.w.y) }))
		t: [5]int
		t[0] = measure(q, fmt.tprintf("king_%s_isolation_64_calls", name), proc(q: ^Bench) { wv.direct_isolate(&q.op, &q.p, q.x, q.w.out, q.w.sx, q.w.y) })
		t[1] = measure(q, fmt.tprintf("king_%s_injective_64_calls", name), proc(q: ^Bench) { run_stream(q, &q.s, nil) })
		t[2] = measure(q, fmt.tprintf("king_%s_colored_4_calls", name), proc(q: ^Bench) { run_stream(q, &q.colored, nil) })
		t[3] = measure(q, fmt.tprintf("king_%s_colored_audited_28_calls", name), proc(q: ^Bench) {
			run_stream(q, &q.colored, nil)
			for &v in q.w.acc { v <<= 2 }
			wv.audit_shared_labels(&q.op, &q.p, &q.colored, q.x, q.w.acc, q.ws.shadow, q.w.sx, q.w.y, q.ws.rows, 5, 100, &q.audit)
		})
		t[4] = measure(q, fmt.tprintf("king_%s_dispatched", name), proc(q: ^Bench) {
			rent, th := wv.RENT_DEFAULT, wv.Wv_Thread{}
			req := wv.Wv_Request{channels = 1, memory_bytes = 1 << 20, max_calls = 1000, epoch_stable = true}
			r := wv.project_blocks(&rent, &req, &q.op, &q.p, nil, &q.colored, q.x, q.ws, &th)
			q.seen ~= r.root
			q.tile = int(r.route)
		})
		record(q, fmt.tprintf("king_%s_dispatched_route", name), q.tile)
		best := min(t[0], t[1], t[2])
		worst = max(worst, (t[2] - best) * 1000 / best) if q.tile == int(wv.Wv_Route.CHROMATIC) else 1_000_000
		for i in 0 ..< 4 { sum_fixed[i] += t[i] }
		sum_adaptive += t[4]
		if !slice.equal(q.ws.out, truth) { return 1 }
	}
	// Dense operators without a graph, where the best route depends on the block count.
	for shape in ([4][2]int{{3, 8}, {16, 8}, {31, 4}, {64, 4}}) {
		setup_dense(q, shape[0], shape[1])
		name := fmt.tprintf("dense_%dx%d", shape[0], shape[1])
		q.op.contract.call_cost_ps = u64(measure(q, fmt.tprintf("%s_one_call", name), proc(q: ^Bench) { gates.dense_eval(&q.dense, q.x, q.w.y) }))
		arm: [wv.Wv_Route]int
		arm[.DIRECT_ISOLATE] = measure(q, fmt.tprintf("%s_isolation", name), proc(q: ^Bench) { wv.direct_isolate(&q.op, &q.p, q.x, q.w.out, q.w.sx, q.w.y) })
		arm[.STREAM_PINCH] = measure(q, fmt.tprintf("%s_walsh", name), proc(q: ^Bench) { run_stream(q, &q.s, nil) })
		arm[.PAIRED_SIGN] = measure(q, fmt.tprintf("%s_paired", name), proc(q: ^Bench) { wv.paired_sign(&q.op, &q.p, q.x, q.w.out, q.w.sx, q.w.y) })
		best := min(arm[.DIRECT_ISOLATE], arm[.STREAM_PINCH], arm[.PAIRED_SIGN])
		measure(q, fmt.tprintf("%s_dispatched", name), proc(q: ^Bench) {
			rent, th := wv.RENT_DEFAULT, wv.Wv_Thread{}
			req := wv.Wv_Request{channels = 1, memory_bytes = 1 << 20, max_calls = 1000, epoch_stable = true}
			r := wv.project_blocks(&rent, &req, &q.op, &q.p, nil, nil, q.x, q.ws, &th)
			q.seen ~= r.root
			q.tile = int(r.route)
		})
		record(q, fmt.tprintf("%s_dispatched_route", name), q.tile)
		worst = max(worst, (arm[wv.Wv_Route(q.tile)] - best) * 1000 / best)
	}
	record(q, "chosen_route_worst_loss_per_mille", worst)

	// Fixed against adaptive choice over 2,000 random jobs, in estimated cost. A fixed route is charged a refusal when
	// it is illegal; only jobs it can do are compared.
	rent := wv.RENT_DEFAULT
	served: [wv.Wv_Route]int
	extra: [wv.Wv_Route]int // per mille above the adaptive choice, summed
	jobs := 0
	for _ in 0 ..< 2000 {
		req := gates.random_request(&q.rng)
		c := wv.rent_choose(&rent, &req, {})
		if c.route == .REFUSE { continue }
		jobs += 1
		for route in wv.Wv_Route {
			one, st := wv.route_price(&rent, &req, route)
			if st != .CERTIFIED_EXACT { continue }
			served[route] += 1
			extra[route] += int(min((one.cost - c.cost) * 1000 / max(c.cost, 1), 1_000_000))
		}
	}
	record(q, "fixed_routes_jobs", jobs)
	for n, route in served { if n != 0 { record(q, fmt.tprintf("fixed_%v_can_do", route), n); record(q, fmt.tprintf("fixed_%v_mean_extra_per_mille", route), extra[route] / n) } }

	// --- shields, with an operator that costs nothing: this is the price of the probes alone ---
	for family in ([4]wv.Wv_Label_Family{.STANDARD, .ODD_PARITY, .EBCH16, .EBCH64}) {
		setup_dense(q, 16, 1)
		wv.labels_make(&q.s, family, 16)
		q.op.eval, q.op.contract.out_bits = free_eval, 20
		record(q, fmt.tprintf("shield_%v_16_probes", family), 1 << q.s.m)
		measure(q, fmt.tprintf("shield_%v_16", family), proc(q: ^Bench) { run_stream(q, &q.s, nil) })
	}

	// --- coded frames: one item, or all ---
	setup_dense(q, 16, 8)
	items := gates.random_vector(&q.rng, 16 * 128, 1)
	q.copy = gates.holo_frames(&q.s, items, 128, gates.everyone(16))
	q.rows = make([]i64, len(q.copy))
	measure(q, "holo_16x128_one_item", proc(q: ^Bench) { wv.holo_pick(&q.s, q.copy, 128, 5, true, q.w.out); q.seen += u64(q.w.out[2]) })
	measure(q, "holo_16x128_all_items", proc(q: ^Bench) { copy(q.rows, q.copy); wv.holo_unpack(&q.s, q.rows, 128, true); q.seen += u64(q.rows[2]) })

	// --- small parts ---
	measure(q, "frame_seal_and_accept_128", proc(q: ^Bench) {
		set := wv.Frame_Set{want = 16}
		id := wv.Wv_Epoch_Slot{op_epoch = 1, arithmetic = wv.ARITH_I64}
		f := wv.frame_seal(&id, 3, q.copy[:128])
		q.seen += u64(wv.frame_accept(&set, &id, &f, q.copy[:128], q.rows))
	})
	measure(q, "dispatch_decision", proc(q: ^Bench) {
		rent := wv.RENT_DEFAULT
		req := wv.Wv_Request{contract = q.op.contract, blocks = 16, channels = 1, memory_bytes = 1 << 20, max_calls = 1000, epoch_stable = true}
		q.seen += wv.rent_choose(&rent, &req, {}).cost
	})
	for v in ([13][2]int{
		{size_of(wv.Wv_Receipt_64), 0}, {size_of(wv.Wv_Epoch_Slot), 1}, {size_of(wv.Wv_Label_Schedule), 2}, {size_of(wv.Wv_Partition), 3}, {size_of(wv.Wv_Operator_Contract), 4},
		{size_of(wv.Wv_Stream), 5}, {size_of(wv.Wv_Audit_State), 6}, {size_of(wv.Wv_Rent_State), 7}, {size_of(wv.Wv_Graph), 8}, {size_of(wv.Wv_Coloring), 9}, {size_of(wv.EBCH64_CHECKS), 10},
		{size_of(wv.Wv_Workspace), 11}, {size_of(wv.Frame_Set), 12},
	}) {
		names := [13]string{"receipt", "epoch_slot", "label_schedule", "partition", "contract", "stream", "audit_state", "rent_state", "graph", "coloring", "ebch64_table", "workspace_header", "frame_set"}
		record(q, fmt.tprintf("bytes_%s", names[v[1]]), v[0])
	}
	record(q, "ignore", int(q.seen & 1))
	strings.write_string(&q.b, "\n}\n")
	if q.refused { fmt.println("A TIMED RUN WAS REFUSED"); return 1 }
	return 0 if os.write_entire_file(fmt.tprintf("%s/timing.json", dir), q.b.buf[:]) == nil else 2
}
