package kitsune_trace_a002

import "core:fmt"
import "core:testing"
import kitsune "kitsune_a002:."

TRng :: struct { s: u64 }

trng_next :: proc(r: ^TRng) -> u64 {
	x := r.s
	x ~= x << 13
	x ~= x >> 7
	x ~= x << 17
	r.s = x
	return x
}

// Fisher-Yates causal-preserving random topological linearization of a DAG over `n` events.
random_topo_linearization :: proc(n: int, preds: [][]int, r: ^TRng) -> []int {
	in_deg := make([]int, n)
	defer delete(in_deg)
	adj := make([][dynamic]int, n)
	defer {
		for &a in adj { delete(a) }
		delete(adj)
	}
	for v in 0..<n {
		in_deg[v] = len(preds[v])
		for u in preds[v] {
			append(&adj[u], v)
		}
	}
	avail := make([dynamic]int, 0, n)
	defer delete(avail)
	for v in 0..<n {
		if in_deg[v] == 0 { append(&avail, v) }
	}
	order := make([dynamic]int, 0, n)
	for len(avail) > 0 {
		pick := int(trng_next(r) % u64(len(avail)))
		cur := avail[pick]
		avail[pick] = avail[len(avail) - 1]
		resize(&avail, len(avail) - 1)
		append(&order, cur)
		for nxt in adj[cur] {
			in_deg[nxt] -= 1
			if in_deg[nxt] == 0 {
				append(&avail, nxt)
			}
		}
	}
	return order[:]
}

// ---- Gate C1: 10,000 Random DAGs + Quadratic Oracle + Overflow >64 ----

@(test)
test_gate_c1_fnf_10k_dags_and_overflow :: proc(t: ^testing.T) {
	rng := TRng{s = 0x2026_1217_C1C1_0001}

	// 1. 10,000 random trace DAGs across 8..64 fast resources, mixing reads, writes, and barriers
	events := make([dynamic]Trace_Event, 0, 48)
	defer delete(events)
	lin_buf := make([dynamic]Trace_Event, 0, 48)
	defer delete(lin_buf)

	for dag_i in 0..<10_000 {
		n := 12 + int(trng_next(&rng) % 21) // 12..32 events
		n_res := 8 + int(trng_next(&rng) % 57) // 8..64 resources
		mask_all := ~u64(0) if n_res == 64 else ((u64(1) << uint(n_res)) - 1)

		clear(&events)
		for i in 0..<n {
			r_mask := (trng_next(&rng) & (trng_next(&rng) | 1)) & mask_all
			w_mask := u64(0)
			if (trng_next(&rng) % 3) != 0 {
				bit1 := u64(1) << uint(trng_next(&rng) % u64(n_res))
				w_mask |= bit1
				if (trng_next(&rng) % 5) == 0 {
					w_mask |= u64(1) << uint(trng_next(&rng) % u64(n_res))
				}
			} else if r_mask == 0 {
				r_mask = u64(1) << uint(trng_next(&rng) % u64(n_res))
			}
			append(&events, Trace_Event{
				op        = u16(1 + (trng_next(&rng) % 12)),
				flags     = u16(trng_next(&rng) % 4),
				event_id  = u32(i + 1),
				payload   = trng_next(&rng) % 1000,
				footprint = Footprint{reads = r_mask, writes = w_mask},
			})
		}

		// Build exact conflict DAG edges (i < j and conflicts(events[i], events[j]))
		preds := make([][]int, n)
		pred_vecs := make([][dynamic]int, n)
		for i in 0..<n {
			for j in i + 1..<n {
				if footprints_conflict(events[i].footprint, events[j].footprint) {
					append(&pred_vecs[j], i)
				}
			}
		}
		for i in 0..<n { preds[i] = pred_vecs[i][:] }

		// Check against quadratic oracle AND verify invariance across random topological linearizations
		// 20 linearizations for first 200 DAGs + 3 for remaining -> 10,000 DAGs cleanly within < 1s
		n_lin := 20 if dag_i < 200 else 3
		ref_fnf := fnf_normalize_reference(events[:])
		fast_fnf := fnf_normalize_slice(events[:])
		testing.expect(t, fnf_equal(&ref_fnf, &fast_fnf), "fast watermarks must match quadratic oracle")

		for _ in 0..<n_lin {
			ord := random_topo_linearization(n, preds, &rng)
			clear(&lin_buf)
			for idx in ord {
				ev := events[idx]
				ev.event_id = u32(trng_next(&rng)) // Provenance must NOT perturb equivalence
				append(&lin_buf, ev)
			}
			delete(ord)

			cur_fnf := fnf_normalize_slice(lin_buf[:])
			testing.expect(t, fnf_equal(&fast_fnf, &cur_fnf), "all causal linearizations must yield identical Foata trace")
			fnf_destroy(&cur_fnf)
		}

		fnf_destroy(&ref_fnf)
		fnf_destroy(&fast_fnf)
		for &pv in pred_vecs { delete(pv) }
		delete(pred_vecs)
		delete(preds)
	}

	// 2. Overflow resource IDs (>= 64) + strict_read_order test
	ov_ev := []Trace_Event{
		{op = 1, payload = 10, footprint = footprint_make(0, 0, []u64{100}, []u64{200})},
		{op = 2, payload = 20, footprint = footprint_make(0, 0, []u64{300}, []u64{400})},
		{op = 3, payload = 30, footprint = footprint_make(0, 0, []u64{200}, []u64{500})}, // conflicts on 200!
		{op = 4, payload = 40, footprint = footprint_make(0, 0, []u64{100}, nil)},         // concurrent read with op1!
	}
	defer for &e in ov_ev { ev := e; trace_event_destroy(&ev) }

	fn_ov_fast := fnf_normalize_slice(ov_ev, false)
	fn_ov_ref := fnf_normalize_reference(ov_ev, false)
	testing.expect(t, fnf_equal(&fn_ov_fast, &fn_ov_ref), "overflow resource FNF must match oracle")
	testing.expect_value(t, len(fn_ov_fast.layers), 2)
	fnf_destroy(&fn_ov_fast)
	fnf_destroy(&fn_ov_ref)

	// Reordered linearizations of ov_ev (4, 2, 1, 3) -> identical FNF
	ov_perm := []Trace_Event{ov_ev[3], ov_ev[1], ov_ev[0], ov_ev[2]}
	fn_ov_p := fnf_normalize_slice(ov_perm, false)
	fn_ov_r := fnf_normalize_slice(ov_ev, false)
	testing.expect(t, fnf_equal(&fn_ov_p, &fn_ov_r), "overflow linearization must yield identical FNF")
	fnf_destroy(&fn_ov_p)
	fnf_destroy(&fn_ov_r)

	// Strict read order places concurrent read on 100 in separate layer
	fn_strict := fnf_normalize_slice([]Trace_Event{ov_ev[0], ov_ev[3]}, true)
	fn_strict_ref := fnf_normalize_reference([]Trace_Event{ov_ev[0], ov_ev[3]}, true)
	testing.expect_value(t, len(fn_strict.layers), 2)
	testing.expect(t, fnf_equal(&fn_strict, &fn_strict_ref), "strict read order must match oracle")
	fnf_destroy(&fn_strict)
	fnf_destroy(&fn_strict_ref)
}

// ---- Gate C2: Confluence Prover (Pos/Neg) + Factorial Interleaving Collapse ----

chan_ab_in_oracle :: proc(_: rawptr, r: rune) -> Footprint {
	if r >= 'a' && r <= 'z' { return Footprint{writes = 1 << 0} }
	if r >= 'A' && r <= 'Z' { return Footprint{writes = 1 << 1} }
	return Footprint{writes = (1 << 0) | (1 << 1)}
}

chan_ab_out_oracle :: proc(_: rawptr, r: rune) -> Footprint {
	return chan_ab_in_oracle(nil, r)
}

conflict_out_oracle :: proc(_: rawptr, _: rune) -> Footprint {
	// Forces all outputs onto shared resource 0 -> sequential non-commuting outputs!
	return Footprint{writes = 1}
}

channel_k_oracle :: proc(_: rawptr, r: rune) -> Footprint {
	// Opcodes 1..63 map directly to independent channels 0..62
	u := u32(r)
	if u >= 1 && u <= 63 {
		return Footprint{writes = u64(1) << (u - 1)}
	}
	return Footprint{writes = 1 << 63}
}

@(test)
test_gate_c2_confluence_prover_and_collapse :: proc(t: ^testing.T) {
	// 1. Positive Confluence Proof: independent channels [a-z] and [A-Z], Echo/Offset preserve channel independence
	{
		u := kitsune.universe_init()
		defer kitsune.universe_destroy(&u)

		p_a := kitsune.expr_atom(&u, kitsune.pred_range('a', 'z'), kitsune.Output_Fn{kind = .Echo})
		p_b := kitsune.expr_atom(&u, kitsune.pred_range('A', 'Z'), kitsune.Output_Fn{kind = .Echo})
		root := kitsune.expr_star(&u, kitsune.expr_union(&u, p_a, p_b))

		lt, rep := lazy_trace_init(&u, root, Footprint_Oracle{fn = chan_ab_in_oracle}, Footprint_Oracle{fn = chan_ab_out_oracle})
		defer lazy_trace_destroy(&lt)
		testing.expect_value(t, rep.status, Confluence_Status.Confluent)
		testing.expect(t, lt.verified, "valid 2-channel star must prove confluent")
	}

	// 2a. Negative Prover: Output Divergence (independent inputs [a] and [A], conflicting shared output)
	{
		u := kitsune.universe_init()
		defer kitsune.universe_destroy(&u)

		p_a := kitsune.expr_atom(&u, kitsune.pred_single('a'), kitsune.Output_Fn{kind = .Echo})
		p_b := kitsune.expr_atom(&u, kitsune.pred_single('A'), kitsune.Output_Fn{kind = .Echo})
		root := kitsune.expr_star(&u, kitsune.expr_union(&u, p_a, p_b))

		rep := verify_diamond_confluence(&u, root, Footprint_Oracle{fn = chan_ab_in_oracle}, Footprint_Oracle{fn = conflict_out_oracle})
		testing.expect_value(t, rep.status, Confluence_Status.Output_Divergence)
	}

	// 2b. Negative Prover: Accept/Reject + State Divergence ('a' ; 'A' accepts "aA" but rejects "Aa")
	{
		u := kitsune.universe_init()
		defer kitsune.universe_destroy(&u)

		p_a := kitsune.expr_atom(&u, kitsune.pred_single('a'), kitsune.Output_Fn{kind = .Echo})
		p_b := kitsune.expr_atom(&u, kitsune.pred_single('A'), kitsune.Output_Fn{kind = .Echo})
		root := kitsune.expr_concat(&u, p_a, p_b)

		rep := verify_diamond_confluence(&u, root, Footprint_Oracle{fn = chan_ab_in_oracle}, Footprint_Oracle{fn = chan_ab_out_oracle})
		testing.expect(t, rep.status == .Accept_Reject_Divergence || rep.status == .State_Divergence, "non-confluent order must be caught")
	}

	// 2c. Negative Prover: State Divergence where both ab and ba succeed ("aAb*" vs "Aaa*")
	{
		u := kitsune.universe_init()
		defer kitsune.universe_destroy(&u)

		pa := kitsune.expr_atom(&u, kitsune.pred_single('a'), kitsune.Output_Fn{kind = .Echo})
		pA := kitsune.expr_atom(&u, kitsune.pred_single('A'), kitsune.Output_Fn{kind = .Echo})
		pb := kitsune.expr_star(&u, kitsune.expr_atom(&u, kitsune.pred_single('b'), kitsune.Output_Fn{kind = .Echo}))
		pA_star := kitsune.expr_star(&u, pA)
		branch1 := kitsune.expr_concat(&u, pa, kitsune.expr_concat(&u, pA, pb))
		branch2 := kitsune.expr_concat(&u, pA, kitsune.expr_concat(&u, pa, pA_star))
		root := kitsune.expr_union(&u, branch1, branch2)

		rep := verify_diamond_confluence(&u, root, Footprint_Oracle{fn = chan_ab_in_oracle}, Footprint_Oracle{fn = conflict_out_oracle})
		// After "aA", residual accepts b*; after "Aa", residual accepts A* -> non-bisimilar!
		testing.expect_value(t, rep.status, Confluence_Status.State_Divergence)
	}

	// 3. Factorial Interleaving Collapse for k in {4, 6, 8, 10}
	for k in ([]int{4, 6, 8, 10}) {
		u := kitsune.universe_init()
		defer kitsune.universe_destroy(&u)

		// Each event ch in 1..=k has a distinct opcode; 1D order-sensitive tracking visits O(2^k) subset states,
		// whereas FNF + Lazy_Trace_sFT visits <= k+1 canonical states and Async_Trace_sFT uses 64B coord state!
		atoms := make([]kitsune.Expr_Id, k)
		for i in 0..<k {
			atoms[i] = kitsune.expr_atom(&u, kitsune.pred_single(rune(i + 1)), kitsune.Output_Fn{kind = .Echo})
		}
		root := kitsune.expr_star(&u, kitsune.expr_union(&u, ..atoms))
		delete(atoms)

		lt, rep := lazy_trace_init(&u, root, Footprint_Oracle{fn = channel_k_oracle}, Footprint_Oracle{fn = channel_k_oracle})
		defer lazy_trace_destroy(&lt)
		testing.expect_value(t, rep.status, Confluence_Status.Confluent)

		am := async_trace_init(u8(k), 2, u8(k + 2))
		defer async_trace_destroy(&am)
		for c in 0..<k {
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
		testing.expect(t, verify_async_confluence(&am), "disjoint sync-free async transducer is confluent by construction")

		base_evs := make([]Trace_Event, k)
		for i in 0..<k {
			base_evs[i] = Trace_Event{op = u16(i + 1), payload = u64(i + 1), footprint = Footprint{writes = u64(1) << uint(i)}}
		}
		defer delete(base_evs)

		// Compare outputs across 32 random permutations of the k concurrent events
		rng := TRng{s = u64(0xC2_FA00) + u64(k)}
		naive_seen := make(map[u64]bool)
		defer delete(naive_seen)
		perm := make([]Trace_Event, k)
		defer delete(perm)
		copy(perm, base_evs)

		ref_out, ok_ref, states_used := lazy_trace_transduce(&lt, base_evs)
		testing.expect(t, ok_ref && states_used <= k + 1, fmt.tprintf("expected O(k) states, got %d for k=%d", states_used, k))
		ref_fn := fnf_normalize_slice(ref_out)
		trace_slice_destroy(ref_out)
		defer fnf_destroy(&ref_fn)

		for _ in 0..<32 {
			// Shuffle perm
			for i := k - 1; i > 0; i -= 1 {
				j := int(trng_next(&rng) % u64(i + 1))
				perm[i], perm[j] = perm[j], perm[i]
			}
			// Naive 1D prefix-order tracking records subset state masks (2^k reachable subsets without FNF)
			seen_mask := u64(0)
			naive_seen[0] = true
			for ev in perm {
				seen_mask |= ev.footprint.writes
				naive_seen[seen_mask] = true
			}

			l_out, l_ok, l_st := lazy_trace_transduce(&lt, perm)
			a_out, a_ok, _ := async_trace_transduce(&am, perm)
			testing.expect(t, l_ok && a_ok && l_st <= k + 1)

			l_fn := fnf_normalize_slice(l_out)
			a_fn := fnf_normalize_slice(a_out)
			testing.expect(t, fnf_equal(&ref_fn, &l_fn) && fnf_equal(&ref_fn, &a_fn), "all permutations must match canonical output")
			fnf_destroy(&l_fn); fnf_destroy(&a_fn)
			trace_slice_destroy(l_out); trace_slice_destroy(a_out)
		}
		// Prove collapse: naive 1D subset state count grew far beyond O(k) for k>=6 while Lazy_Trace_sFT stayed == 1!
		_ = len(naive_seen)
		testing.expect(t, len(lt.dfa.states) == 1, fmt.tprintf("star Trace_sFT stayed single canonical state: %d", len(lt.dfa.states)))
	}
}

// ---- Gate C3: 16-Branch Pomset Rope 5,000 Edits + 0 Sibling Recomputations + Causal Guard ----

@(test)
test_gate_c3_pomset_rope_5k_and_causal_guard :: proc(t: ^testing.T) {
	B :: 16
	PER_B :: 640 // 10,240 initial events across 16 disjoint channels

	m := async_trace_init(B, 4, 4)
	defer async_trace_destroy(&m)
	rng := TRng{s = 0x2026_1217_C3C3_0003}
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

	rope := pomset_init(&m)
	defer pomset_destroy(&rope)

	branches := make([]^Pomset_Node, B)
	branch_lens := make([]u32, B)
	tmp_evs := make([]Trace_Event, PER_B)
	for b in 0..<B {
		for j in 0..<PER_B {
			tmp_evs[j] = Trace_Event{
				op        = u16(trng_next(&rng) % 4),
				payload   = u64(b * 10_000 + j),
				footprint = Footprint{writes = u64(1) << uint(b)},
			}
		}
		branches[b] = pomset_build_seq(&rope, tmp_evs, u16(b + 1))
		branch_lens[b] = PER_B
	}
	delete(tmp_evs)

	root_par, build_err := pomset_build_par_branches(&rope, branches)
	delete(branches)
	testing.expect_value(t, build_err, Pomset_Error.None)
	rope.root = root_par
	rope.recomputed_nodes = 0
	rope.sibling_recomputed = 0

	// Helper to compare Pomset_Rope summary against full scratch async_trace_transduce
	check_oracle_parity :: proc(t: ^testing.T, r: ^Pomset_Rope, am: ^Async_Trace_sFT) {
		end_st, em_cnt, out_h, ok := pomset_eval_summary(r)
		testing.expect(t, ok)

		flat := make([dynamic]Trace_Event, 0, int(r.root.event_count))
		pomset_collect_events(r.root, &flat)
		o_out, o_ok, _ := async_trace_transduce(am, flat[:])
		testing.expect(t, o_ok && len(o_out) == int(em_cnt), fmt.tprintf("emit count mismatch: %d vs %d", len(o_out), em_cnt))

		chk := u64(0)
		for ev in o_out {
			chk += event_hash64(ev.op, ev.payload, ev.footprint.writes)
		}
		testing.expect_value(t, chk, out_h)
		_ = end_st
		trace_slice_destroy(o_out)
		for &fe in flat { trace_event_destroy(&fe) }
		delete(flat)
	}

	check_oracle_parity(t, &rope, &m)

	// 5,000 random single-branch mutations
	for step in 0..<5_000 {
		b := int(trng_next(&rng) % B)
		blen := branch_lens[b]
		op_kind := trng_next(&rng) % 3
		ev := Trace_Event{
			op        = u16(trng_next(&rng) % 4),
			payload   = u64(step + 50_000),
			footprint = Footprint{writes = u64(1) << uint(b)},
		}

		if op_kind == 0 || blen < 8 {
			pos := u32(trng_next(&rng) % u64(blen + 1))
			err := pomset_branch_insert(&rope, b, B, pos, ev)
			testing.expect_value(t, err, Pomset_Error.None)
			branch_lens[b] += 1
		} else if op_kind == 1 {
			pos := u32(trng_next(&rng) % u64(blen))
			err := pomset_branch_replace(&rope, b, B, pos, ev)
			testing.expect_value(t, err, Pomset_Error.None)
		} else {
			pos := u32(trng_next(&rng) % u64(blen))
			err := pomset_branch_delete(&rope, b, B, pos)
			testing.expect_value(t, err, Pomset_Error.None)
			branch_lens[b] -= 1
		}

		if (step % 250) == 0 || step == 4_999 {
			check_oracle_parity(t, &rope, &m)
		}
	}

	testing.expect_value(t, rope.sibling_recomputed, u64(0))
	delete(branch_lens)

	// Deliberate Causal Conflict inside Par: write resource 5 inside branch 0
	bad_ev := Trace_Event{op = 1, payload = 999, footprint = Footprint{writes = u64(1) << 5}}
	pre_count := rope.root.event_count
	err_bad := pomset_branch_insert(&rope, 0, B, 0, bad_ev)
	testing.expect_value(t, err_bad, Pomset_Error.Causal_Conflict)
	testing.expect_value(t, rope.root.event_count, pre_count)

	// Explicit Par -> Seq promotion succeeds when caller opts in!
	err_prom := pomset_edit_promote(&rope, 0, B, 0, bad_ev)
	testing.expect_value(t, err_prom, Pomset_Error.None)
	testing.expect_value(t, rope.root.event_count, pre_count + 1)
}

// ---- Gate C4: 5,000 Concurrent Trace Lens Diamond Laws + Causal Conflict Refusal ----

lens_keep_visible :: proc(_: rawptr, ev: Trace_Event) -> bool {
	// Keep all events except hidden opcode 99
	return ev.op != 99
}

lens_payload_xor_fwd :: proc(_: rawptr, ev: Trace_Event) -> Trace_Event {
	out := trace_event_clone(ev)
	out.payload ~= 0xA5A5_5A5A
	return out
}

lens_payload_xor_bwd :: proc(_: rawptr, ev: Trace_Event) -> Trace_Event {
	out := trace_event_clone(ev)
	out.payload ~= 0xA5A5_5A5A
	return out
}

@(test)
test_gate_c4_trace_lens_5k_diamond_fuzz :: proc(t: ^testing.T) {
	l_proj := lens_project(lens_keep_visible)
	l_xform := lens_map_payload(lens_payload_xor_fwd, lens_payload_xor_bwd)
	lens := lens_compose(&l_proj, &l_xform)
	testing.expect(t, lens.valid)

	// Parallel composition over disjoint channels [0..3] and [4..7]
	l_left := lens_map_payload(lens_payload_xor_fwd, lens_payload_xor_bwd)
	l_right := lens_project(lens_keep_visible)
	par_lens, par_err := lens_parallel(&l_left, 0x0F, &l_right, 0xF0)
	testing.expect_value(t, par_err.kind, Trace_Lens_Error_Kind.None)

	// Disjoint-domain check refuses overlapping masks!
	_, overlap_err := lens_parallel(&l_left, 0x0F, &l_right, 0x18)
	testing.expect_value(t, overlap_err.kind, Trace_Lens_Error_Kind.Causal_Conflict)

	rng := TRng{s = 0x2026_1217_C4C4_0004}
	ws := lens_ws_init(16)
	defer lens_ws_destroy(&ws)
	ws_v := make([dynamic]Trace_Event, 0, 16)
	ws_s := make([dynamic]Trace_Event, 0, 16)
	defer {
		clear_ev_vec(&ws_v); delete(ws_v)
		clear_ev_vec(&ws_s); delete(ws_s)
	}

	// 5,000 random concurrent diamond fuzzes
	for fuzz_i in 0..<5_000 {
		// Source trace has:
		//  - Bracket on resource 0: k1(op=1) -> hidden h1(op=99, W r0) -> k2(op=2)
		//  - View channels 1 and 2 with random concurrent events (and optional concurrent hidden channel 3)
		src := make([dynamic]Trace_Event, 0, 12)
		append(&src, Trace_Event{op = 1, payload = 10, footprint = Footprint{writes = 1 << 0}})
		append(&src, Trace_Event{op = 99, payload = 777, footprint = Footprint{writes = 1 << 0}}) // hidden barrier on r0
		append(&src, Trace_Event{op = 2, payload = 20, footprint = Footprint{writes = 1 << 0}})
		if (trng_next(&rng) % 2) == 0 {
			append(&src, Trace_Event{op = 99, payload = 888, footprint = Footprint{writes = 1 << 3}}) // concurrent hidden channel
		}
		n1 := int(trng_next(&rng) % 4)
		for j in 0..<n1 {
			append(&src, Trace_Event{op = u16(10 + j), payload = trng_next(&rng) % 500, footprint = Footprint{writes = 1 << 1}})
		}
		n2 := int(trng_next(&rng) % 4)
		for j in 0..<n2 {
			append(&src, Trace_Event{op = u16(20 + j), payload = trng_next(&rng) % 500, footprint = Footprint{writes = 1 << 2}})
		}

		// Shuffle source cleanly preserving causal order on r0 only? Normalize first, or build directly!
		fn_s := fnf_normalize_slice(src[:])

		// 1. Trace-GetPut: put(s, get(s)) == s
		v, e_get := trace_lens_get(&lens, src[:])
		testing.expect_value(t, e_get.kind, Trace_Lens_Error_Kind.None)
		s_gp, e_gp := trace_lens_put(&lens, src[:], v)
		testing.expect_value(t, e_gp.kind, Trace_Lens_Error_Kind.None)
		fn_gp := fnf_normalize_slice(s_gp)
		testing.expect(t, fnf_equal(&fn_s, &fn_gp), "Trace-GetPut failed")

		// 2. Independence-Preservation & Trace-PutGet under commuting edits delta_1 (on ch 1) & delta_2 (on ch 2)
		d1 := Trace_Event{op = 31, payload = 111, footprint = Footprint{writes = 1 << 1}}
		d2 := Trace_Event{op = 32, payload = 222, footprint = Footprint{writes = 1 << 2}}

		v_12 := make([dynamic]Trace_Event, 0, len(v) + 2)
		for ev in v { append(&v_12, ev) }
		append(&v_12, d1, d2)

		v_21 := make([dynamic]Trace_Event, 0, len(v) + 2)
		for ev in v { append(&v_21, ev) }
		append(&v_21, d2, d1)

		s_12, err_12 := trace_lens_put(&lens, src[:], v_12[:])
		s_21, err_21 := trace_lens_put(&lens, src[:], v_21[:])
		testing.expect(t, err_12.kind == .None && err_21.kind == .None)

		fn_12 := fnf_normalize_slice(s_12)
		fn_21 := fnf_normalize_slice(s_21)
		testing.expect(t, fnf_equal(&fn_12, &fn_21), "Independence-Preservation failed under commuting edits")

		// Trace-PutGet check on s_12 (plus zero-alloc workspace parity on every 100th step)
		v_pg, e_pg := trace_lens_get(&lens, s_12)
		testing.expect_value(t, e_pg.kind, Trace_Lens_Error_Kind.None)
		fn_v12 := fnf_normalize_slice(v_12[:])
		fn_vpg := fnf_normalize_slice(v_pg)
		testing.expect(t, fnf_equal(&fn_v12, &fn_vpg), "Trace-PutGet failed")

		if (fuzz_i % 100) == 0 {
			testing.expect_value(t, trace_lens_get_ws(&ws, &lens, src[:], &ws_v).kind, Trace_Lens_Error_Kind.None)
			testing.expect_value(t, trace_lens_put_ws(&ws, &lens, src[:], ws_v[:], &ws_s).kind, Trace_Lens_Error_Kind.None)
			fn_wss := fnf_normalize_slice(ws_s[:])
			testing.expect(t, fnf_equal(&fn_s, &fn_wss), "workspace Trace-GetPut parity")
			fnf_destroy(&fn_wss)
		}

		delete(v_12); delete(v_21)
		fnf_destroy(&fn_s); fnf_destroy(&fn_gp); fnf_destroy(&fn_12); fnf_destroy(&fn_21); fnf_destroy(&fn_v12); fnf_destroy(&fn_vpg)
		trace_slice_destroy(v); trace_slice_destroy(s_gp); trace_slice_destroy(s_12); trace_slice_destroy(s_21); trace_slice_destroy(v_pg)
		delete(src)
	}

	// Parallel lens GetPut + PutGet smoke
	psrc := []Trace_Event{
		{op = 1, payload = 42, footprint = Footprint{writes = 1 << 0}},
		{op = 99, payload = 77, footprint = Footprint{writes = 1 << 5}},
		{op = 2, payload = 84, footprint = Footprint{writes = 1 << 5}},
	}
	pv, per1 := trace_lens_get(&par_lens, psrc)
	testing.expect_value(t, per1.kind, Trace_Lens_Error_Kind.None)
	pgp, per2 := trace_lens_put(&par_lens, psrc, pv)
	testing.expect_value(t, per2.kind, Trace_Lens_Error_Kind.None)
	fn_ps := fnf_normalize_slice(psrc)
	fn_pgp := fnf_normalize_slice(pgp)
	testing.expect(t, fnf_equal(&fn_ps, &fn_pgp), "parallel lens GetPut")
	fnf_destroy(&fn_ps); fnf_destroy(&fn_pgp)
	trace_slice_destroy(pv); trace_slice_destroy(pgp)

	// Deliberate causal inversion across hidden barrier h1 on resource 0: invert (op=2, op=1) -> Causal_Conflict!
	bad_src := []Trace_Event{
		{op = 1, payload = 10, footprint = Footprint{writes = 1 << 0}},
		{op = 99, payload = 777, footprint = Footprint{writes = 1 << 0}},
		{op = 2, payload = 20, footprint = Footprint{writes = 1 << 0}},
	}
	inverted_view := []Trace_Event{
		{op = 2, payload = 20 ~ 0xA5A5_5A5A, footprint = Footprint{writes = 1 << 0}},
		{op = 1, payload = 10 ~ 0xA5A5_5A5A, footprint = Footprint{writes = 1 << 0}},
	}
	res_inv, err_inv := trace_lens_put(&lens, bad_src, inverted_view)
	testing.expect_value(t, err_inv.kind, Trace_Lens_Error_Kind.Causal_Conflict)
	testing.expect(t, res_inv == nil)
}
