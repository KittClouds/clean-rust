package symphonia_gates

import "core:fmt"
import "core:simd"
import "core:strings"
import "core:time"
import sy "../src"

// Native times: each body runs in batches; the figures are the smallest and the middle batch, in picoseconds
// per item. Kept apart from the gate results, which hold no clock readings.

sink: u64

Bench :: struct { name: string, items: int, body: proc(n: int) }

bench :: proc(b: ^strings.Builder, name: string, items_per_call: int, calls: int, body: proc(n: int)) {
	t: [31]int
	body(calls)
	for &v in t {
		a := time.tick_now()
		body(calls)
		v = int(time.duration_nanoseconds(time.tick_since(a)))
	}
	for i in 1..<len(t) { x := t[i]; j := i; for j > 0 && t[j - 1] > x { t[j] = t[j - 1]; j -= 1 }; t[j] = x }
	per := calls * items_per_call
	if strings.to_string(b^)[strings.builder_len(b^) - 2] != ' ' || strings.to_string(b^)[strings.builder_len(b^) - 1] != ' ' { strings.write_string(b, ",\n  ") }
	fmt.sbprintf(b, "%q: [%d, %d]", name, t[0] * 1000 / per, t[len(t) / 2] * 1000 / per)
}

tb: struct {
	bytes, out: [4096]u8,
	sparse, dense, full: Net,
	o8, o8d, o8f: sy.Osc(u8),
	o16: sy.Osc(u16),
	sym: sy.Symmetria, tot: []i64,
	ent, ent_busy: sy.Entrainment,
	cp: sy.Counterpoint, cpf: sy.Cp_Full,
	prog, prog_poll: sy.Tl_Prog, expr: sy.Tl_Expr, root: int,
	tx: sy.Bus_Tx, rx: sy.Bus_Rx,
	c: sy.Conductor, s, room, back: sy.Symphonia, conf: sy.Sy_Config,
	image: []u8, world: Pipe_World, t: int, queue: [16]u8, qh, qt: int,
}

timing :: proc() -> string {
	b := strings.builder_make()
	fmt.sbprint(&b, "{\"unit\": \"picoseconds per item [fastest batch, median batch] of 31\",\n  ")
	r := sy.rng_make(5)
	for &x, i in tb.bytes { x = u8(sy.rng_u64(&r)); tb.out[i] = u8(sy.rng_u64(&r)) }
	bench(&b, "triangle_branch_per_lane", 4096, 200, proc(n: int) { for _ in 0..<n { s: i32; for x in tb.bytes { s += sy.tri8_branch(x) }; tb.bytes[0] += 1; sink += u64(s) } })
	bench(&b, "triangle_branchless_per_lane", 4096, 200, proc(n: int) { for _ in 0..<n { s: i32; for x in tb.bytes { s += sy.tri8(x) }; tb.bytes[0] += 1; sink += u64(s) } })
	bench(&b, "triangle_lut_per_lane", 4096, 200, proc(n: int) { for _ in 0..<n { s: i32; for x in tb.bytes { s += sy.tri8_lut(x) }; tb.bytes[0] += 1; sink += u64(s) } })
	bench(&b, "triangle_packed_u64_per_lane", 4096, 200, proc(n: int) { p := (cast([^]u64)&tb.bytes[0])[:512]; for _ in 0..<n { s: u64; for x in p { s ~= sy.tri8_swar(x) }; tb.bytes[0] += 1; sink += s } })
	bench(&b, "triangle_simd32_per_lane", 4096, 200, proc(n: int) {
		for _ in 0..<n { a: #simd[32]u8; for i := 0; i < 4096; i += 32 { a = simd.bit_xor(a, sy.tri8_simd(simd.from_slice(#simd[32]u8, tb.bytes[i:i + 32]))) }; tb.bytes[0] += 1; sink += u64(simd.extract(a, 0)) }
	})
	bench(&b, "weight_times_force_multiply_per_lane", 4096, 200, proc(n: int) { for _ in 0..<n { s: i32; for x, i in tb.bytes { s += i32(tb.out[i]) * sy.tri8(x) }; tb.bytes[0] += 1; sink += u64(s) } })
	bench(&b, "weight_times_force_shift_add_per_lane", 4096, 200, proc(n: int) { for _ in 0..<n { s: i32; for x, i in tb.bytes { w, f := tb.out[i], sy.tri8(x); for k in u32(0)..<8 { s += (f << k) & -i32((w >> k) & 1) } }; tb.bytes[0] += 1; sink += u64(s) } })
	tb.sparse, tb.dense, tb.full = net_shape(.SPARSE, 512, 1), net_random(256, 1, 4, 1), net_shape(.COMPLETE, 256, 1)
	tb.o8, tb.o8d, tb.o8f, tb.o16 = osc_make(u8, 512, 1), osc_make(u8, 256, 1), osc_make(u8, 256, 1), osc_make(u16, 512, 1)
	_ = sy.cadence_set(&tb.o8, &tb.sparse.g, GAIN_MODE, GAIN_BASE); _ = sy.cadence_set(&tb.o8d, &tb.dense.g, GAIN_MODE, GAIN_BASE)
	_ = sy.cadence_set(&tb.o8f, &tb.full.g, GAIN_MODE, GAIN_BASE); _ = sy.cadence_set(&tb.o16, &tb.sparse.g, GAIN_MODE, GAIN_BASE)
	for &f in tb.o8.freq { f = i32(sy.rng_below(&r, 5)) - 2 } // keep the phases moving
	bench(&b, "osc_step_u8_sparse_per_arc", 2 * tb.sparse.g.m, 200, proc(n: int) { for _ in 0..<n { sink += u64(sy.osc_step(&tb.o8, &tb.sparse.g, 1)) } })
	bench(&b, "osc_step_u16_sparse_per_arc", 2 * tb.sparse.g.m, 200, proc(n: int) { for _ in 0..<n { sink += u64(sy.osc_step(&tb.o16, &tb.sparse.g, 1)) } })
	bench(&b, "osc_step_u8_dense_per_arc", 2 * tb.dense.g.m, 40, proc(n: int) { for _ in 0..<n { sink += u64(sy.osc_step(&tb.o8d, &tb.dense.g, 1)) } })
	bench(&b, "complete_256_plain_per_node", 256, 10, proc(n: int) { for _ in 0..<n { sink += u64(sy.osc_step(&tb.o8f, &tb.full.g, 1)) } })
	bench(&b, "complete_256_histogram_per_node", 256, 10, proc(n: int) { for _ in 0..<n { sink += u64(sy.dense_step(tb.o8f.phase, tb.o8f.res, u32(tb.o8f.shift[0]))) } })
	bench(&b, "complete_4096_histogram_per_node", 4096, 10, proc(n: int) { @(static) res: [4096]i32; for _ in 0..<n { sink += u64(sy.dense_step(tb.bytes[:], res[:], 14)) } })
	tb.sym = {res = make([]i32, tb.sparse.g.m), shift = make([]u8, tb.sparse.g.m), delta = make([]i32, 512)}
	_ = sy.symmetria_gains(&tb.sym, &tb.sparse.g, EDGE_BASE)
	tb.tot = make([]i64, 512)
	for &v in tb.tot { v = i64(sy.rng_below(&r, 256)) }
	bench(&b, "symmetria_step_per_edge", tb.sparse.g.m, 200, proc(n: int) { for _ in 0..<n { sink += u64(sy.symmetria_step(&tb.sym, &tb.sparse.g, tb.tot)) } })
	bench(&b, "energy_descend_20_sweeps_per_node_sweep", 256 * 20, 2, proc(n: int) { for i in 0..<n { o := osc_make(u8, 256, u64(i)); d := sy.energy_descend(&tb.dense.g, o.phase, tb.o8d.shift, 20, 0); sink += u64(d.commits); delete(o.phase); delete(o.freq); delete(o.res); delete(o.force); delete(o.shift) } })
	_ = sy.entrain_init(&tb.ent, ENT)
	for t in 0..<4000 { _ = sy.entrain_predict(&tb.ent); sy.entrain_observe(&tb.ent, ENT, t % 13 == 5) }
	bench(&b, "entrainment_tick_bank_asleep", 1, 20000, proc(n: int) { @(static) t := 4000; for _ in 0..<n { sink += u64(sy.entrain_predict(&tb.ent)); sy.entrain_observe(&tb.ent, ENT, t % 13 == 5); t += 1 } })
	bench(&b, "entrainment_tick_bank_awake", 1, 20000, proc(n: int) { @(static) t := 0; r := ENT; r.sleep_after = 0; for _ in 0..<n { sink += u64(sy.entrain_predict(&tb.ent_busy)); sy.entrain_observe(&tb.ent_busy, r, t % 13 == 5); t += 1 } })
	for p, ch in ([4]u8{7, 11, 13, 17}) { _ = sy.cp_set_channel(&tb.cp, ch, p, 0) }
	bench(&b, "counterpoint_compact_tick_32_features", 1, 5000, proc(n: int) { @(static) r := sy.Rng{3}; for _ in 0..<n { sink += u64(sy.cp_predict(&tb.cp, CP, 0)); sy.cp_observe(&tb.cp, CP, u32(sy.rng_u64(&r) & sy.rng_u64(&r) & sy.rng_u64(&r))) } })
	bench(&b, "counterpoint_full_tick_32_features", 1, 5000, proc(n: int) { @(static) r := sy.Rng{3}; @(static) ph: [4]u8; p := [4]u8{7, 11, 13, 17}; for _ in 0..<n { sy.cp_full_observe(&tb.cpf, CP, ph, p, u32(sy.rng_u64(&r) & sy.rng_u64(&r) & sy.rng_u64(&r))); sy.cp_tick_channels(p, &ph) }; sink += u64(tb.cpf.score[0][0][0]) })
	x0, _ := sy.tl_add(&tb.expr, .ATOM, x = 30, y = 7)
	x1, _ := sy.tl_add(&tb.expr, .ATOM, x = 45, y = 22)
	x2, _ := sy.tl_add(&tb.expr, .ATOM, x = 28, y = 3)
	x3, _ := sy.tl_add(&tb.expr, .AND, x0, x1)
	tb.root, _ = sy.tl_add(&tb.expr, .AND, x3, x2)
	_, _ = sy.tl_compile(&tb.expr, tb.root, &tb.prog)
	bench(&b, "obligation_polling_with_remainders_per_tick", 1, 100000, proc(n: int) { @(static) t: u64; for _ in 0..<n { t += 1; hit := t % tb.expr.node[0].x == tb.expr.node[0].y && t % tb.expr.node[1].x == tb.expr.node[1].y && t % tb.expr.node[2].x == tb.expr.node[2].y; if hit { sink += 1 } } })
	bench(&b, "obligation_compiled_countdown_per_tick", 1, 100000, proc(n: int) { for _ in 0..<n { if sy.tl_tick(&tb.prog) { sink += 1 } } })
	bench(&b, "obligation_event_jump_per_firing_1260_ticks", 1, 100000, proc(n: int) { for _ in 0..<n { s, _ := sy.tl_next(&tb.prog, 1 << 40); sink += s } })
	bench(&b, "obligation_compile_three_way", 1, 2000, proc(n: int) { p: sy.Tl_Prog; for _ in 0..<n { _, _ = sy.tl_compile(&tb.expr, tb.root, &p); sink += p.leaf[0].down } })
	bench(&b, "phasebus_send_and_receive_per_tick", 1, 50000, proc(n: int) { for _ in 0..<n { if tb.tx.at == 0 { tb.tx.sym = {1, 2, 3, 4, 5} }; d, f := sy.bus_receive(&tb.rx, BUS, sy.bus_send(&tb.tx, BUS)); if d { sink += u64(f.sym[1]) } } })
	bench(&b, "explicit_message_queue_push_and_pop_per_symbol", 1, 100000, proc(n: int) { for i in 0..<n { if tb.qt - tb.qh < 16 { tb.queue[tb.qt & 15] = u8(i); tb.qt += 1 }; if tb.qt > tb.qh { sink += u64(tb.queue[tb.qh & 15]); tb.qh += 1 } } })
	_ = sy.cd_init(&tb.c, CD, 3)
	w := cd_world(24, 1, 8, 3)
	tb.c.net.delay_hi = 3
	for i in 0..<24 { _ = sy.cd_add(&tb.c, CD, i, u32(sy.rng_below(&r, 16))) }
	for i in 0..<24 { for j in 0..<i { if (w.adj[i] >> uint(j)) & 1 != 0 { _ = sy.cd_connect(&tb.c, i, j) } } }
	bench(&b, "conductorless_tick_24_nodes", 1, 3000, proc(n: int) { for _ in 0..<n { sy.cd_tick(&tb.c, CD, ONES[:]); if sy.cd_may_run(&tb.c, CD, 3) { sink += 1 } } })
	tb.conf = pipe_config()
	pipe_start(&tb.s, &tb.conf, 7)
	tb.world = pipe_world(7)
	bench(&b, "whole_coprocessor_tick", 1, 1000, proc(n: int) { for _ in 0..<n { o := sy.sy_tick(&tb.s, &tb.conf, pipe_seen(&tb.world, tb.t), 0, ONES[:]); tb.t += 1; sink += u64(o.ran) } })
	tb.image = make([]u8, sy.STATE_BYTES)
	bench(&b, "state_encode", 1, 20, proc(n: int) { for _ in 0..<n { sink += u64(sy.state_encode(&tb.s, &tb.conf, tb.image)) } })
	bench(&b, "state_decode_checked", 1, 20, proc(n: int) { for _ in 0..<n { sink += u64(sy.state_decode(tb.image, &tb.conf, &tb.room, &tb.back)) } })
	size :: proc(b: ^strings.Builder, k: string, v: int) { fmt.sbprintf(b, ",\n    %q: %d", k, v) }
	fmt.sbprint(&b, ",\n  \"bytes\": {\n    \"oscillator_core_per_node_u8\": 14")
	size(&b, "oscillator_core_per_node_u16", 15)
	size(&b, "topology_per_edge_excluding_weights", 2 * (2 + 4) + 4)
	size(&b, "weights_per_edge", 6)
	size(&b, "residual_per_node", 4); size(&b, "residual_per_edge_symmetria", 5); size(&b, "residual_sparse_slot", size_of(sy.Residual_Slot))
	size(&b, "temporal_evidence_entrainment", size_of(sy.Entrainment)); size(&b, "admitted_rhythm", size_of(sy.Ent_Pred))
	size(&b, "memberships_counterpoint_live_table", size_of(sy.Cp_Table)); size(&b, "memberships_counterpoint_three_contexts", size_of(sy.Counterpoint)); size(&b, "memberships_full_histograms", size_of(sy.Cp_Full))
	size(&b, "metamorph_four_contexts", size_of(sy.Metamorph)); size(&b, "choir_dense_64", size_of(sy.Choir))
	size(&b, "phasebus_sender", size_of(sy.Bus_Tx)); size(&b, "phasebus_receiver", size_of(sy.Bus_Rx))
	size(&b, "conductorless_per_node", size_of(sy.Cd_Node)); size(&b, "conductorless_all", size_of(sy.Conductor))
	size(&b, "obligation_program_general", size_of(sy.Tl_Prog)); size(&b, "obligation_compiled_leaf", size_of(sy.Tl_Leaf)); size(&b, "pipeline_obligation", size_of(sy.Sy_Task) + size_of(sy.Sy_Worker))
	size(&b, "scratch_discord", size_of(sy.Discord_Scratch)); size(&b, "scratch_chroma", size_of(sy.Chroma_Scratch))
	size(&b, "whole_state", size_of(sy.Symphonia)); size(&b, "state_header", size_of(sy.State_Header))
	fmt.sbprintf(&b, "\n  }},\n  \"sink\": %d\n}}\n", sink & 1)
	return strings.to_string(b)
}
