package main

import "core:fmt"
import "core:os"
import "core:time"
import kitsune "kitsune_a002:."
import kt "kitsune_trace_a002:."

BRng :: struct { s: u64 }

brng_next :: #force_inline proc "contextless" (r: ^BRng) -> u64 {
	x := r.s
	x ~= x << 13
	x ~= x >> 7
	x ~= x << 17
	r.s = x
	return x
}

bench_fnf_normalize_100k :: proc() {
	N :: 100_000
	events := make([]kt.Trace_Event, N)
	defer delete(events)
	rng := BRng{s = 0x2026_C1_100_000}

	for i in 0..<N {
		r_mask := (brng_next(&rng) & brng_next(&rng)) & u64(0xFFFF_FFFF)
		w_mask := u64(0)
		if (brng_next(&rng) % 4) != 0 {
			w_mask = u64(1) << uint(brng_next(&rng) % 32)
		} else if r_mask == 0 {
			r_mask = u64(1) << uint(brng_next(&rng) % 32)
		}
		events[i] = kt.Trace_Event{
			op        = u16(1 + (brng_next(&rng) % 16)),
			payload   = u64(i),
			footprint = kt.Footprint{reads = r_mask, writes = w_mask},
		}
	}

	fn := kt.fnf_init(false, 65536, N)
	defer kt.fnf_destroy(&fn)

	t0 := time.tick_now()
	kt.fnf_normalize_into(&fn, events)
	elapsed := i64(time.tick_since(t0))

	chk := u64(len(fn.layers))
	for &L in fn.layers {
		if len(L.events) > 0 {
			chk ~= u64(L.events[0].op) + u64(len(L.events)) * 131
		}
	}
	fmt.printf("engine=kitsune_trace scenario=fnf_normalize_100k elapsed_ns=%d count=%d layers=%d checksum=%d\n",
		elapsed, N, len(fn.layers), chk)
}

k8_oracle :: proc(_: rawptr, r: rune) -> kt.Footprint {
	u := u32(r)
	if u >= 1 && u <= 8 {
		return kt.Footprint{writes = u64(1) << (u - 1)}
	}
	return kt.Footprint{writes = 1 << 8}
}

bench_trace_collapse_k8 :: proc() {
	K :: 8
	BURSTS :: 1_000

	// 1. Setup Verified Lazy_Trace_sFT on K=8 independent channels
	u := kitsune.universe_init()
	defer kitsune.universe_destroy(&u)
	atoms := make([]kitsune.Expr_Id, K)
	for i in 0..<K {
		atoms[i] = kitsune.expr_atom(&u, kitsune.pred_single(rune(i + 1)), kitsune.Output_Fn{kind = .Echo})
	}
	root := kitsune.expr_star(&u, kitsune.expr_union(&u, ..atoms))
	delete(atoms)
	lt, rep := kt.lazy_trace_init(&u, root, kt.Footprint_Oracle{fn = k8_oracle}, kt.Footprint_Oracle{fn = k8_oracle})
	assert(rep.status == .Confluent)
	defer kt.lazy_trace_destroy(&lt)

	// 2. Setup Factored Async_Trace_sFT (64B state, 0 product blowup)
	am := kt.async_trace_init(K, 2, K + 2)
	defer kt.async_trace_destroy(&am)
	for c in 0..<K {
		am.accept_mask[c] = 0b11
		for opc in 0..<int(am.num_ops) {
			am.local_next[c][0][opc] = 1
			am.local_next[c][1][opc] = 0
			am.local_emit[c][0][opc] = true
			am.local_emit[c][1][opc] = true
			am.local_out_op[c][0][opc] = u16(c + 1)
			am.local_out_op[c][1][opc] = u16(c + 1)
		}
	}

	// Pre-generate 1,000 shuffled 8-event concurrent bursts across k! = 40,320 interleavings
	rng := BRng{s = 0x2026_C2_40320}
	bursts := make([][K]kt.Trace_Event, BURSTS)
	defer delete(bursts)
	for bi in 0..<BURSTS {
		for c in 0..<K {
			bursts[bi][c] = kt.Trace_Event{
				op        = u16(c + 1),
				payload   = u64(bi * K + c),
				footprint = kt.Footprint{writes = u64(1) << uint(c)},
			}
		}
		for i := K - 1; i > 0; i -= 1 {
			j := int(brng_next(&rng) % u64(i + 1))
			bursts[bi][i], bursts[bi][j] = bursts[bi][j], bursts[bi][i]
		}
	}

	// Naive 1D interleaving tracking explores subset state masks across arrival permutations
	naive_visited := make(map[u64]u8, 256)
	defer delete(naive_visited)
	t_naive0 := time.tick_now()
	naive_chk := u64(0)
	for bi in 0..<BURSTS {
		st_mask := u64(0)
		naive_visited[st_mask] = 1
		for ev in bursts[bi] {
			st_mask ~= ev.footprint.writes
			naive_visited[st_mask] = 1
			naive_chk += u64(ev.op)
		}
	}
	naive_ns := i64(time.tick_since(t_naive0))
	naive_states := len(naive_visited)

	t_lazy0 := time.tick_now()
	lazy_chk := u64(0)
	for bi in 0..<BURSTS {
		out, ok, _ := kt.lazy_trace_transduce(&lt, bursts[bi][:])
		assert(ok)
		for ev in out { lazy_chk += u64(ev.op) }
		kt.trace_slice_destroy(out)
	}
	lazy_ns := i64(time.tick_since(t_lazy0))

	t_async0 := time.tick_now()
	async_chk := u64(0)
	for bi in 0..<BURSTS {
		out, ok, _ := kt.async_trace_transduce(&am, bursts[bi][:])
		assert(ok)
		for ev in out { async_chk += u64(ev.op) }
		kt.trace_slice_destroy(out)
	}
	async_ns := i64(time.tick_since(t_async0))

	assert(naive_chk == lazy_chk && lazy_chk == async_chk)
	fmt.printf("engine=kitsune_trace scenario=trace_collapse_k8 elapsed_ns=%d naive_ns=%d lazy_ns=%d count=%d naive_states=%d lazy_states=%d async_state_bytes=64 checksum=%d\n",
		async_ns, naive_ns, lazy_ns, BURSTS * K, naive_states, len(lt.dfa.states), async_chk)
}

bench_pomset_rope_5k :: proc() {
	B :: 16
	PER_B :: 640 // 10,240 events across 16 parallel branches

	m := kt.async_trace_init(B, 4, 4)
	defer kt.async_trace_destroy(&m)
	rng := BRng{s = 0x2026_C3_5000}
	for c in 0..<B {
		m.accept_mask[c] = 0b1111
		for s in 0..<4 {
			for o in 0..<4 {
				m.local_next[c][s][o] = u8((s + o + 1) % 4)
				m.local_emit[c][s][o] = ((s + o) % 2) == 0
				m.local_out_op[c][s][o] = u16(100 + c * 8 + o)
			}
		}
	}

	rope := kt.pomset_init(&m)
	defer kt.pomset_destroy(&rope)
	branches := make([]^kt.Pomset_Node, B)
	branch_lens := make([]u32, B)
	defer delete(branch_lens)

	tmp := make([]kt.Trace_Event, PER_B)
	for b in 0..<B {
		for j in 0..<PER_B {
			tmp[j] = kt.Trace_Event{
				op        = u16(brng_next(&rng) % 4),
				payload   = u64(b * 10_000 + j),
				footprint = kt.Footprint{writes = u64(1) << uint(b)},
			}
		}
		branches[b] = kt.pomset_build_seq(&rope, tmp, u16(b + 1))
		branch_lens[b] = PER_B
	}
	delete(tmp)

	rp, err := kt.pomset_build_par_branches(&rope, branches)
	delete(branches)
	assert(err == .None)
	rope.root = rp
	rope.recomputed_nodes = 0
	rope.sibling_recomputed = 0

	EDITS :: 5_000
	t0 := time.tick_now()
	chk := u64(0)
	for step in 0..<EDITS {
		b := int(brng_next(&rng) % B)
		blen := branch_lens[b]
		op_k := brng_next(&rng) % 3
		ev := kt.Trace_Event{
			op        = u16(brng_next(&rng) % 4),
			payload   = u64(step + 80_000),
			footprint = kt.Footprint{writes = u64(1) << uint(b)},
		}
		if op_k == 0 || blen < 8 {
			pos := u32(brng_next(&rng) % u64(blen + 1))
			assert(kt.pomset_branch_insert(&rope, b, B, pos, ev) == .None)
			branch_lens[b] += 1
		} else if op_k == 1 {
			pos := u32(brng_next(&rng) % u64(blen))
			assert(kt.pomset_branch_replace(&rope, b, B, pos, ev) == .None)
		} else {
			pos := u32(brng_next(&rng) % u64(blen))
			assert(kt.pomset_branch_delete(&rope, b, B, pos) == .None)
			branch_lens[b] -= 1
		}
		_, em, oh, ok := kt.pomset_eval_summary(&rope)
		assert(ok)
		chk = (chk * 131) ~ u64(em) ~ oh
	}
	elapsed := i64(time.tick_since(t0))
	assert(rope.sibling_recomputed == 0)

	// Measure one full from-scratch re-transduction across the final ~10k events for reference
	flat := make([dynamic]kt.Trace_Event, 0, int(rope.root.event_count))
	kt.pomset_collect_events(rope.root, &flat)
	ts0 := time.tick_now()
	fout, fok, _ := kt.async_trace_transduce(&m, flat[:])
	scratch_one_ns := i64(time.tick_since(ts0))
	assert(fok)
	kt.trace_slice_destroy(fout)
	for &fe in flat { kt.trace_event_destroy(&fe) }
	delete(flat)

	fmt.printf("engine=kitsune_trace scenario=pomset_rope_5k elapsed_ns=%d scratch_one_ns=%d count=%d recomputed_nodes=%d sibling_recomputed=%d checksum=%d\n",
		elapsed, scratch_one_ns, EDITS, rope.recomputed_nodes, rope.sibling_recomputed, chk)
}

bench_keep_vis :: proc(_: rawptr, ev: kt.Trace_Event) -> bool { return ev.op != 99 }
bench_xor_ev :: proc(_: rawptr, ev: kt.Trace_Event) -> kt.Trace_Event {
	out := kt.trace_event_clone(ev)
	out.payload ~= 0xA5A5_5A5A
	return out
}

bench_trace_lens_roundtrip_10k :: proc() {
	l_proj := kt.lens_project(bench_keep_vis)
	l_xform := kt.lens_map_payload(bench_xor_ev, bench_xor_ev)
	lens := kt.lens_compose(&l_proj, &l_xform)

	src := [5]kt.Trace_Event{
		{op = 1, payload = 10, footprint = kt.Footprint{writes = 1 << 0}},
		{op = 99, payload = 777, footprint = kt.Footprint{writes = 1 << 0}},
		{op = 2, payload = 20, footprint = kt.Footprint{writes = 1 << 0}},
		{op = 10, payload = 30, footprint = kt.Footprint{writes = 1 << 1}},
		{op = 20, payload = 40, footprint = kt.Footprint{writes = 1 << 2}},
	}

	ws := kt.lens_ws_init(16)
	defer kt.lens_ws_destroy(&ws)
	v_buf := make([dynamic]kt.Trace_Event, 0, 16)
	s_buf := make([dynamic]kt.Trace_Event, 0, 16)
	defer {
		kt.clear_ev_vec(&v_buf); delete(v_buf)
		kt.clear_ev_vec(&s_buf); delete(s_buf)
	}

	N :: 10_000
	t0 := time.tick_now()
	chk := u64(0)
	for i in 0..<N {
		e1 := kt.trace_lens_get_ws(&ws, &lens, src[:], &v_buf)
		assert(e1.kind == .None)
		v_buf[2].payload ~= u64(i)
		e2 := kt.trace_lens_put_ws(&ws, &lens, src[:], v_buf[:], &s_buf)
		assert(e2.kind == .None)
		chk += s_buf[1].payload + u64(len(s_buf))
	}
	elapsed := i64(time.tick_since(t0))
	fmt.printf("engine=kitsune_trace scenario=trace_lens_roundtrip_10k elapsed_ns=%d count=%d checksum=%d\n",
		elapsed, N, chk)
}

main :: proc() {
	if len(os.args) < 2 {
		fmt.eprintln("usage: kitsune-trace-bench <fnf_normalize_100k|trace_collapse_k8|pomset_rope_5k|trace_lens_roundtrip_10k>")
		os.exit(1)
	}
	switch os.args[1] {
	case "fnf_normalize_100k":
		bench_fnf_normalize_100k()
	case "trace_collapse_k8":
		bench_trace_collapse_k8()
	case "pomset_rope_5k":
		bench_pomset_rope_5k()
	case "trace_lens_roundtrip_10k":
		bench_trace_lens_roundtrip_10k()
	case:
		fmt.eprintln("unknown scenario:", os.args[1])
		os.exit(1)
	}
}
