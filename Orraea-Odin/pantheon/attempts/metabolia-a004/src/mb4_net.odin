package pantheon_metabolia_a004

// ============================================================================
// PANTHEON-METABOLIA-a004 (VIVARIUM) · Two-Phase Query+Adapt Multigraph Engine
// - 12 genuine live native donor types (ZERO local analogues!)
// - Pure read-only Query phase (mb4_query_pre) at CURRENT addr_t & ctx_id
//   using scratch ports (ZERO mutation, ZERO double-pop, ZERO label access!)
// - Explicit Adaptation phase (mb4_adapt_step) consuming BIT/WORD/MAG/GAIN/GATE
// - Real Tarjan SCC cycle detection
// - Real subgraph duplication preserving internal edges
// - 14 expanded habitats with longer dwell (T_PH = 256)
// - Full causal verification ladder + single-donor baselines
// ============================================================================

import "core:time"
import lst  "../../../../liquid_transducer-a003/src"
import qst3 "../../../../qst-v3/src"
import qst2 "../../../../qst/v2"
import sg2  "../../../../synaptogenesis-a002/src"
import act  "../../../../act/src"
import xbar "../../../../crossbar/src"
import chr  "../../../../chronocyte/src"
import hm   "../../../../homeostasis/src"
import crd  "../../../../credit/src"
import holo "../../../../holo/src"
import pal  "../../../../palindromia/src"
import wv   "../../../../walshveil/src"

Mb4_Slot :: struct {
	lst_cell   : lst.Lst_Cell_640,
	qst3_state : qst3.Parity(64, 1),
	qst2_state : qst2.Parity(64, 1),
	sg2_sp     : sg2.Gda2_Sparse_64,
	mem_word   : u64,
	obs_word   : u64,
	hist       : [8]i32,
	hist_pos   : u8,
	prev_bit   : u8,
	last_gain  : i16,
	last_mag   : i32,
	last_gate  : u8,
	same_run   : u16,
	flip_run   : u16,
	initialized: u8,
}

Mb4_Runtime :: struct {
	graph        : Mb4_Graph,
	slots        : [MAX_NODES]Mb4_Slot,
	out_ports    : [MAX_NODES]Mb4_Port_Val,
	edge_buf     : [MAX_EDGES][MAX_DELAY]Mb4_Port_Val,
	edge_valid   : [MAX_EDGES][MAX_DELAY]u8,
	tick         : u32,
	rng_state    : u64,
	last_pred    : u8,
	last_err     : u8,
	last_y       : u8,
	delay_cursor : u8,
}

mb4_init_slot :: proc "contextless" (sl: ^Mb4_Slot, nd: Mb4_Node) {
	sl^ = {}
	plast := lst.Lst_Plasticity.SELECTIVE
	if nd.cfg_a == 0 { plast = .OFF }
	else if nd.cfg_a == 1 { plast = .RELEARN }
	lst.lst_cell_init(&sl.lst_cell, plast)
	sl.mem_word = u64(0xA5A5_5A5A_1234_5678) ~ (u64(nd.instance_id) * 0x9E37_79B9_7F4A_7C15)
	sl.last_gain = 1
	sl.initialized = 1
}

mb4_runtime_init :: proc "contextless" (rt: ^Mb4_Runtime, g: ^Mb4_Graph, rng_seed: u64) {
	rt^ = {}
	rt.graph = g^
	rt.rng_state = rng_seed ~ 0x9E37_79B9_7F4A_7C15
	seen: [MAX_NODES]bool
	for i in 0 ..< int(g.n_nodes) {
		sl_idx := int(g.nodes[i].state_slot) % MAX_NODES
		if !seen[sl_idx] {
			mb4_init_slot(&rt.slots[sl_idx], g.nodes[i])
			seen[sl_idx] = true
		}
	}
}

// Accumulate one typed signal preserving valid_mask (absent != zero!)
mb4_accum_port :: #force_inline proc "contextless" (dst: ^Mb4_Port_Val, src: Mb4_Port_Val, pk: Mb4_Port_Kind, w: i8) {
	pb := mb4_port_bit(pk)
	if (src.valid_mask & pb) == 0 { return }
	switch pk {
	case .BIT:
		b := src.bit & 1
		if w < 0 { b ~= 1 }
		dst.bit = (dst.bit ~ b) & 1
	case .WORD:
		dst.word ~= src.word
	case .MAG:
		dst.mag += src.mag * i32(w)
	case .GAIN:
		if (dst.valid_mask & PORT_MASK_GAIN) == 0 {
			dst.gain = max(1, min(6, src.gain))
		} else {
			dst.gain = max(1, min(6, dst.gain + src.gain * i16(w)))
		}
	case .GATE:
		dst.gate |= (src.gate & 1)
	}
	dst.valid_mask |= pb
}

// ============================================================================
// Tarjan SCC Cycle Analysis (true strongly connected components!)
// ============================================================================
mb4_tarjan_scc :: proc "contextless" (g: ^Mb4_Graph) -> (n_sccs, n_nontrivial, max_size: int) {
	n := int(g.n_nodes)
	if n <= 0 { return 0, 0, 0 }
	idx_counter := 0
	disc: [MAX_NODES]int
	low:  [MAX_NODES]int
	on_st: [MAX_NODES]bool
	stk:  [MAX_NODES]int
	sp := 0
	for i in 0 ..< n { disc[i] = -1 }

	dfs :: proc "contextless" (
		u: int, g: ^Mb4_Graph, n: int,
		idx_counter: ^int, disc, low: ^[MAX_NODES]int, on_st: ^[MAX_NODES]bool,
		stk: ^[MAX_NODES]int, sp: ^int, n_sccs, n_nontrivial, max_size: ^int,
	) {
		disc[u] = idx_counter^
		low[u] = idx_counter^
		idx_counter^ += 1
		stk[sp^] = u; sp^ += 1
		on_st[u] = true

		for e in 0 ..< int(g.n_edges) {
			if int(g.edges[e].src) != u { continue }
			v := int(g.edges[e].dst)
			if v >= n { continue }
			if disc[v] == -1 {
				dfs(v, g, n, idx_counter, disc, low, on_st, stk, sp, n_sccs, n_nontrivial, max_size)
				if low[v] < low[u] { low[u] = low[v] }
			} else if on_st[v] {
				if disc[v] < low[u] { low[u] = disc[v] }
			}
		}
		if low[u] == disc[u] {
			sz := 0
			for {
				sp^ -= 1
				w := stk[sp^]
				on_st[w] = false
				sz += 1
				if w == u { break }
			}
			n_sccs^ += 1
			if sz >= 2 { n_nontrivial^ += 1 }
			if sz > max_size^ { max_size^ = sz }
		}
	}

	for i in 0 ..< n {
		if disc[i] == -1 {
			dfs(i, g, n, &idx_counter, &disc, &low, &on_st, &stk, &sp, &n_sccs, &n_nontrivial, &max_size)
		}
	}
	return
}

mb4_analyze_topology :: proc "contextless" (g: ^Mb4_Graph) -> Mb4_Topology_Stats {
	st: Mb4_Topology_Stats
	st.valid = (mb4_validate_graph(g) == .OK)
	n := int(g.n_nodes); m := int(g.n_edges)
	st.n_nodes = n; st.n_edges = m

	kind_cnt: [NUM_DONORS]int
	period_seen: [17]bool
	sg_seen: [MAX_SUBGRAPHS]bool
	pair_cnt: [MAX_NODES][MAX_NODES]int
	in_deg: [MAX_NODES]int
	cfg_h: [MAX_NODES]u64
	u_cfg := 0

	for i in 0 ..< n {
		nd := g.nodes[i]
		kind_cnt[int(nd.tile_kind) % NUM_DONORS] += 1
		if int(nd.period) < 17 { period_seen[int(nd.period)] = true }
		sg_seen[int(nd.subgraph_id) % MAX_SUBGRAPHS] = true
		if nd.share_group != 0 { st.n_shared_instances += 1 }
		ch := mb4_mix64(u64(nd.tile_kind) | (u64(nd.role) << 8) | (u64(nd.period) << 16),
			u64(nd.cfg_a) | (u64(nd.cfg_b) << 16) | (u64(nd.cfg_c) << 32) | (u64(nd.act_mode) << 48))
		dup := false
		for j in 0 ..< u_cfg { if cfg_h[j] == ch { dup = true; break } }
		if !dup { cfg_h[u_cfg] = ch; u_cfg += 1 }
	}
	st.unique_configs = u_cfg
	for k in 0 ..< NUM_DONORS {
		if kind_cnt[k] > 0 { st.unique_tile_kinds += 1 }
		if kind_cnt[k] > st.max_same_kind { st.max_same_kind = kind_cnt[k] }
	}
	for p in 0 ..< 17 { if period_seen[p] { st.n_distinct_periods += 1 } }
	for s in 0 ..< MAX_SUBGRAPHS { if sg_seen[s] { st.n_subgraphs += 1 } }

	for e in 0 ..< m {
		ed := g.edges[e]
		si := int(ed.src); di := int(ed.dst)
		if si >= n || di >= n { continue }
		in_deg[di] += 1
		pair_cnt[si][di] += 1
		if si == di { st.n_self_loops += 1 }
		if ed.is_feedback != 0 || si >= di || ed.delay > 0 { st.n_feedback_edges += 1 }
	}
	for i in 0 ..< n {
		if in_deg[i] >= 2 { st.n_convergent_nodes += 1 }
		for j in 0 ..< n { if pair_cnt[i][j] >= 2 { st.n_parallel_pairs += 1 } }
	}
	st.n_sccs, st.n_nontrivial_sccs, st.max_scc_size = mb4_tarjan_scc(g)
	st.has_multi_inst = (st.max_same_kind >= 2)
	st.has_hetero_repeat = (st.has_multi_inst && st.unique_tile_kinds >= 2)
	return st
}

// ============================================================================
// PHASE 1: PURE READ-ONLY QUERY AT CURRENT (addr, ctx_id)!
// Uses scratch ONLY — NEVER mutates acquired state, NEVER consumes obs_y,
// NEVER pops edge_buf, NEVER advances clocks or evidence counters!
// ============================================================================
mb4_eff_addr :: #force_inline proc "contextless" (nd: Mb4_Node, addr, ctx_id: u8) -> u8 {
	shift := int(nd.cfg_b) & 63
	ctx_off := (int(ctx_id) * 16) if (nd.role == .ROUTER || nd.tile_kind == .LST || nd.tile_kind == .SG2) else 0
	return u8((int(addr) + shift + ctx_off) & 63)
}

mb4_query_node :: proc "contextless" (
	rt: ^Mb4_Runtime, ni: int, addr, ctx_id: u8, inp: Mb4_Port_Val,
) -> (out: Mb4_Port_Val) {
	nd := rt.graph.nodes[ni]
	sl := &rt.slots[int(nd.state_slot) % MAX_NODES]
	ea := mb4_eff_addr(nd, addr, ctx_id)
	out.valid_mask = mb4_tile_out_ports(nd.tile_kind)

	switch nd.tile_kind {
	case .LST:
		// Pure read of acquired crystal/liquid LUT at CURRENT address ea!
		b := u8((sl.lst_cell.lut >> ea) & 1)
		if (inp.valid_mask & PORT_MASK_BIT) != 0 && nd.role == .SYNTHESIZER {
			b ~= inp.bit
		}
		if nd.cfg_d != 0 { b ~= 1 }
		out.bit = b
		out.word = sl.lst_cell.lut
		out.mag = i32(sl.lst_cell.phase) * 16 + i32(sl.lst_cell.last.flags)
		out.gain = sl.last_gain
		out.gate = 1 if (sl.lst_cell.last.flags & lst.LST_FLAG_MISMATCH) != 0 else 0

	case .QST3:
		// Pure read of QST-V3 current signed/turned Walsh code at ea!
		b := u8((sl.qst3_state.code[0] >> ea) & 1)
		if nd.cfg_d != 0 { b ~= 1 }
		out.bit = b
		out.word = sl.qst3_state.code[0]
		out.mag = i32(sl.qst3_state.top)
		out.gain = sl.last_gain
		out.gate = sl.last_gate

	case .QST2:
		b := u8((sl.qst2_state.code[0] >> ea) & 1)
		if nd.cfg_d != 0 { b ~= 1 }
		out.bit = b
		out.word = sl.qst2_state.code[0]
		out.mag = i32(sl.qst2_state.top)
		out.gain = sl.last_gain
		out.gate = sl.last_gate

	case .SG2:
		// Pure read of real physically-sparse Gda2_Sparse_64 at incoming (ea, ctx_id)!
		q_idx := [2]u8{ea & 63, u8((int(ctx_id) * 31 + 17) & 63)}
		q_val := [2]i64{1, 1}
		pred, _ := sg2.sg2_sp_predict(&sl.sg2_sp, q_idx[:], q_val[:])
		b := u8(pred & 1)
		if nd.cfg_d != 0 { b ~= 1 }
		out.bit = b
		out.mag = i32(pred) * 16
		out.gain = sl.last_gain
		out.gate = 1 if pred != 0 else 0

	case .ACT:
		// Pure read of 32B hillclimbed SiLU/GELU PWL on incoming magnitude!
		tbl := act.act_make_pwl_from_knots(act.ACT_SILU_KNOTS_PASS2 if nd.cfg_a == 0 else act.ACT_GELU_KNOTS_PASS2)
		x := i16(max(-1024, min(1024, int(inp.mag if (inp.valid_mask & PORT_MASK_MAG) != 0 else sl.last_mag))))
		bs := act.ACT_SILU_BS if nd.cfg_a == 0 else act.ACT_GELU_BS
		qs := act.ACT_SILU_QS if nd.cfg_a == 0 else act.ACT_GELU_QS
		y := act.act_pwl_q8(x, &tbl, bs, qs)
		out.mag = i32(max(-2047, min(2047, y)))
		out.bit = (1 if y >= 0 else 0) ~ (nd.cfg_d & 1)
		out.gain = i16(max(1, min(6, (abs(out.mag) >> 6) + 1)))
		out.gate = 1 if abs(out.mag) >= i32(max(8, int(nd.cfg_c) * 4)) else 0

	case .XBAR:
		b := u8((sl.mem_word >> ea) & 1) ~ (nd.cfg_d & 1)
		out.bit = b
		out.word = sl.mem_word
		out.mag = i32(sl.mem_word & 0xFF) - 128
		out.gate = sl.last_gate

	case .CHR:
		b := u8((sl.mem_word >> ea) & 1) ~ (nd.cfg_d & 1)
		out.bit = b
		out.word = sl.mem_word
		out.mag = sl.last_mag
		out.gain = sl.last_gain
		out.gate = sl.last_gate

	case .HM:
		out.bit = u8((sl.last_mag & 1) ~ i32(nd.cfg_d & 1))
		out.mag = sl.last_mag
		out.gain = max(1, sl.last_gain)
		out.gate = sl.last_gate

	case .CRD:
		out.bit = (1 if sl.hist[0] >= 0 else 0) ~ (nd.cfg_d & 1)
		out.mag = sl.hist[0]
		out.gain = max(1, sl.last_gain)
		out.gate = sl.last_gate

	case .HOLO:
		w := sl.mem_word
		if nd.cfg_b != 0 && ctx_id == 1 { w = ~w }
		b := u8((w >> ea) & 1) ~ (nd.cfg_d & 1)
		out.bit = b
		out.word = w
		out.mag = sl.last_mag
		out.gain = max(1, sl.last_gain)
		out.gate = sl.last_gate

	case .PAL:
		b := u8((sl.mem_word >> ea) & 1) ~ (nd.cfg_d & 1)
		out.bit = b
		out.word = sl.mem_word
		out.mag = sl.last_mag
		out.gate = sl.last_gate

	case .WV:
		b := sl.prev_bit ~ (nd.cfg_d & 1)
		out.bit = b
		out.mag = sl.last_mag
		out.gain = max(1, sl.last_gain)
		out.gate = sl.last_gate
	}
	return out
}

mb4_query_pre :: proc "contextless" (
	rt: ^Mb4_Runtime, addr, ctx_id: u8, scratch: ^Mb4_Query_Scratch, lesion_node: int = -1,
) -> u8 {
	n := int(rt.graph.n_nodes)
	m := int(rt.graph.n_edges)
	cur := int(rt.delay_cursor) % MAX_DELAY
	scratch^ = {}

	// Peek scheduled delayed signals WITHOUT consuming them!
	for e in 0 ..< m {
		ed := rt.graph.edges[e]
		di := int(ed.dst)
		if di >= n { continue }
		if rt.edge_valid[e][cur] != 0 {
			mb4_accum_port(&scratch.in_ports[di], rt.edge_buf[e][cur], ed.port_kind, ed.weight)
		}
	}

	// Read-only evaluation of every node at current (addr, ctx_id)
	for i in 0 ..< n {
		out := mb4_query_node(rt, i, addr, ctx_id, scratch.in_ports[i])
		if i == lesion_node { out = {} }
		scratch.out_ports[i] = out
		for e in 0 ..< m {
			ed := rt.graph.edges[e]
			if int(ed.src) != i || ed.delay != 0 { continue }
			di := int(ed.dst)
			if di <= i || di >= n { continue }
			if ed.cond_gate == 1 && ((out.valid_mask & PORT_MASK_GATE) == 0 || out.gate == 0) { continue }
			if ed.cond_gate == 2 && ((out.valid_mask & PORT_MASK_GATE) != 0 && out.gate != 0) { continue }
			mb4_accum_port(&scratch.in_ports[di], out, ed.port_kind, ed.weight)
		}
	}

	vote := 0
	n_out := 0
	for i in 0 ..< n {
		if rt.graph.nodes[i].is_output != 0 {
			n_out += 1
			if scratch.out_ports[i].bit != 0 { vote += 1 } else { vote -= 1 }
		}
	}
	if n_out == 0 { return scratch.out_ports[0].bit & 1 }
	if vote > 0 { return 1 }
	if vote < 0 { return 0 }
	return rt.graph.readout_bias & 1
}

// ============================================================================
// PHASE 2: ADAPTATION TRANSACTION (Consumes obs_y, all 5 port kinds, pops
// delayed buffers, advances clocks, pushes feedback/delay edges!)
// ============================================================================
mb4_adapt_node :: proc "contextless" (
	rt: ^Mb4_Runtime, ni: int, addr, ctx_id, obs_y: u8, inp: Mb4_Port_Val, sc: ^Mb4_Scores,
) -> (out: Mb4_Port_Val, changed: bool, osc: bool, conv: bool, divg: bool) {
	nd := rt.graph.nodes[ni]
	sl := &rt.slots[int(nd.state_slot) % MAX_NODES]
	ea := mb4_eff_addr(nd, addr, ctx_id)
	eb := u64(1) << ea

	// Activation gating
	if nd.act_mode == .PERIODIC && nd.period > 1 && (int(rt.tick) % int(nd.period)) != 0 {
		if sc != nil { sc.gated_skipped += 1 }
		return rt.out_ports[ni], false, false, false, false
	}
	if nd.act_mode == .ON_ERR && rt.last_err == 0 {
		if sc != nil { sc.gated_skipped += 1 }
		return rt.out_ports[ni], false, false, false, false
	}
	if nd.act_mode == .GATED && (inp.valid_mask & PORT_MASK_GATE) != 0 && inp.gate == 0 {
		if sc != nil { sc.gated_skipped += 1 }
		return rt.out_ports[ni], false, false, false, false
	}

	eff_gain := inp.gain if (inp.valid_mask & PORT_MASK_GAIN) != 0 else i16(1)
	out.valid_mask = mb4_tile_out_ports(nd.tile_kind)

	switch nd.tile_kind {
	case .LST:
		// Consumes GATE (shield persistent cell), BIT (optional XOR input), GAIN (repeat ticks <= 2)!
		lbl: lst.Lst_Label = .ONE if obs_y == 1 else .ZERO
		if (inp.valid_mask & PORT_MASK_GATE) != 0 && inp.gate != 0 && nd.role == .PERSISTENT {
			lbl = .NONE
		}
		if (inp.valid_mask & PORT_MASK_BIT) != 0 && nd.role == .SYNTHESIZER && lbl != .NONE {
			lbl = .ONE if ((obs_y ~ inp.bit) & 1) == 1 else .ZERO
		}
		o: u8 = 0
		reps := max(1, min(2, int(eff_gain))) if (inp.valid_mask & PORT_MASK_GAIN) != 0 else 1
		for _ in 0 ..< reps {
			o, _ = lst.lst_tick(&sl.lst_cell, ea, lbl)
		}
		if nd.cfg_d != 0 { o ~= 1 }
		out.bit = o & 1
		out.word = sl.lst_cell.lut
		out.mag = i32(sl.lst_cell.phase) * 16 + i32(sl.lst_cell.last.flags)
		out.gain = 1 if sl.lst_cell.phase == .LIQUID else (2 if sl.lst_cell.phase == .VISCOUS else 0)
		out.gate = 1 if (sl.lst_cell.last.flags & lst.LST_FLAG_MISMATCH) != 0 else 0
		if sc != nil { sc.donor_calls[0] += 1 }

	case .QST3:
		// REPAIRED: upstream WORD input is NOT overwritten — XOR-blended if present!
		sl.obs_word = (sl.obs_word & ~eb) | (u64(obs_y) << ea)
		mask_w := sl.obs_word
		if (inp.valid_mask & PORT_MASK_WORD) != 0 && inp.word != 0 {
			mask_w ~= inp.word
		}
		sign := qst3.Sign.EITHER if nd.cfg_a == 0 else qst3.Sign.KNOWN
		eager := (nd.cfg_c & 1) != 0
		key, whts := qst3.parity_step(&sl.qst3_state, sign, [1]u64{mask_w}, eager)
		code := qst3.walsh_code(key, 64, 1)
		b := u8((code[0] >> ea) & 1)
		if nd.cfg_d != 0 { b ~= 1 }
		out.bit = b
		out.word = code[0]
		out.mag = i32(sl.qst3_state.top)
		out.gate = u8(whts & 1)
		out.gain = 2 if whts > 0 else 1
		if sc != nil { sc.donor_calls[1] += 1 }

	case .QST2:
		sl.obs_word = (sl.obs_word & ~eb) | (u64(obs_y) << ea)
		mask_w := sl.obs_word
		if (inp.valid_mask & PORT_MASK_WORD) != 0 && inp.word != 0 {
			mask_w ~= inp.word
		}
		pol := qst2.Policy{fixed = max(0, nd.cfg_a), eager = ((nd.cfg_c & 1) != 0)}
		key, whts := qst2.parity_step(&sl.qst2_state, pol, [1]u64{mask_w})
		code := qst2.walsh_code(key, 64, 1)
		b := u8((code[0] >> ea) & 1)
		if nd.cfg_d != 0 { b ~= 1 }
		out.bit = b
		out.word = code[0]
		out.mag = i32(sl.qst2_state.top)
		out.gate = u8(whts & 1)
		out.gain = 2 if whts > 0 else 1
		if sc != nil { sc.donor_calls[2] += 1 }

	case .SG2:
		// Real physically-sparse Gda2_Sparse_64 online learning!
		cls := u8(obs_y & 1)
		step_v := i64(max(1, min(6, int(eff_gain))))
		if (inp.valid_mask & PORT_MASK_GATE) != 0 && inp.gate != 0 && nd.role == .PERSISTENT {
			step_v = 0
		}
		if step_v > 0 {
			old_i := sg2.sg2_sp_find(&sl.sg2_sp, ea & 63, cls)
			new_v := (sl.sg2_sp.val[old_i] + step_v) if old_i >= 0 else step_v
			if new_v > 64 { new_v = 64 }
			if !sg2.sg2_sp_upsert(&sl.sg2_sp, ea & 63, cls, new_v, false) {
				sg2.sg2_sp_evict_smallest_and_insert(&sl.sg2_sp, ea & 63, cls, new_v)
			}
			// Also gently reinforce context-coupled entry
			ctx_r := u8((int(ctx_id) * 31 + 17) & 63)
			ci := sg2.sg2_sp_find(&sl.sg2_sp, ctx_r, cls)
			cv := (sl.sg2_sp.val[ci] + 1) if ci >= 0 else 1
			if cv > 64 { cv = 64 }
			_ = sg2.sg2_sp_upsert(&sl.sg2_sp, ctx_r, cls, cv, false)
		}
		q_idx := [2]u8{ea & 63, u8((int(ctx_id) * 31 + 17) & 63)}
		q_val := [2]i64{1, 1}
		pred, _ := sg2.sg2_sp_predict(&sl.sg2_sp, q_idx[:], q_val[:])
		out.bit = u8(pred & 1) ~ (nd.cfg_d & 1)
		out.mag = i32(pred) * 16
		out.gain = i16(step_v)
		out.gate = 1 if pred != 0 else 0
		if sc != nil { sc.donor_calls[3] += 1 }

	case .ACT:
		tbl := act.act_make_pwl_from_knots(act.ACT_SILU_KNOTS_PASS2 if nd.cfg_a == 0 else act.ACT_GELU_KNOTS_PASS2)
		raw_x := inp.mag if (inp.valid_mask & PORT_MASK_MAG) != 0 else (i32(64) if obs_y == 1 else i32(-64))
		x := i16(max(-1024, min(1024, int(raw_x))))
		bs := act.ACT_SILU_BS if nd.cfg_a == 0 else act.ACT_GELU_BS
		qs := act.ACT_SILU_QS if nd.cfg_a == 0 else act.ACT_GELU_QS
		y := act.act_pwl_q8(x, &tbl, bs, qs)
		out.mag = i32(max(-2047, min(2047, y)))
		out.bit = (1 if y >= 0 else 0) ~ (nd.cfg_d & 1)
		out.gain = i16(max(1, min(6, (abs(out.mag) >> 6) + 1)))
		out.gate = 1 if abs(out.mag) >= i32(max(8, int(nd.cfg_c) * 4)) else 0
		if sc != nil { sc.donor_calls[4] += 1 }

	case .XBAR:
		sl.obs_word = (sl.obs_word & ~eb) | (u64(obs_y) << ea)
		src_w := inp.word if (inp.valid_mask & PORT_MASK_WORD) != 0 else sl.obs_word
		x_buf: [64]i32
		signs: [64]i8
		for j in 0 ..< 64 {
			x_buf[j] = 1 if ((src_w >> uint(j)) & 1) != 0 else -1
			signs[j] = 1 if (((j + int(nd.cfg_a)) & 1) == 0) else -1
		}
		sig := xbar.cb_sfwht_sign_u64(x_buf[:], signs[:])
		sl.mem_word = sig
		out.word = sig
		out.bit = u8((sig >> ea) & 1) ~ (nd.cfg_d & 1)
		out.mag = i32(sig & 0xFF) - 128
		out.gate = 1 if (sig & 1) != 0 else 0
		if sc != nil { sc.donor_calls[5] += 1 }

	case .CHR:
		in_w := inp.word if (inp.valid_mask & PORT_MASK_WORD) != 0 else sl.obs_word
		in_w = (in_w & ~eb) | (u64(obs_y) << ea)
		ca := [1]u64{sl.mem_word}
		cb := [1]u64{in_w ~ u64(nd.cfg_b)}
		co: [1]u64
		carry := chr.chr_add_bk(ca[:], cb[:], co[:])
		sh := uint(max(0, min(7, int(nd.cfg_a))))
		sl.mem_word = (co[0] << sh) | (co[0] >> (64 - sh)) if sh > 0 else co[0]
		out.word = sl.mem_word
		out.bit = u8((sl.mem_word >> ea) & 1) ~ (nd.cfg_d & 1)
		out.mag = i32(sl.mem_word & 0xFF) - 128
		out.gate = u8(carry & 1)
		out.gain = 1 + i16(carry & 1)
		if sc != nil { sc.donor_calls[6] += 1 }

	case .HM:
		raw_m := abs(inp.mag) + (16 if rt.last_err != 0 else 1)
		sh := uint(max(2, min(6, int(nd.cfg_a))))
		g_base := max(1, min(6, int(nd.cfg_b)))
		th := max(1, int(nd.cfg_c))
		r_q, ok := hm.hm_rsqrt_exact_q(u128(raw_m), sh)
		r_i32 := i32(min(u128(2047), r_q)) if ok else 0
		g_out := g_base
		if ok && int(r_q) < th { g_out = max(1, g_base - 1) }
		out.mag = r_i32
		out.gain = i16(g_out)
		out.gate = 1 if (ok && int(r_q) < th) else 0
		out.bit = u8((r_i32 & 1) ~ i32(nd.cfg_d & 1))
		if sc != nil { sc.donor_calls[7] += 1 }

	case .CRD:
		gs := max(1, min(4, int(nd.cfg_a)))
		ev := i32(1) if rt.last_err != 0 else i32(-1)
		cv := [4]i32{inp.mag, sl.hist[0], i32(nd.cfg_b), ev * i32(gs)}
		co: [4]i32
		crd.crd_rmsnorm_unit_q6(cv[:], 2, co[:])
		sl.hist[0] = co[0]
		out.mag = co[0]
		out.bit = (1 if co[0] >= 0 else 0) ~ (nd.cfg_d & 1)
		out.gain = i16(max(1, min(6, (abs(co[0]) >> 4) + 1)))
		out.gate = 1 if abs(co[0]) >= i32(max(8, int(nd.cfg_c))) else 0
		if sc != nil { sc.donor_calls[8] += 1 }

	case .HOLO:
		rot := max(1, min(15, int(nd.cfg_a)))
		in_w := inp.word if (inp.valid_mask & PORT_MASK_WORD) != 0 else sl.obs_word
		if nd.cfg_b != 0 && ctx_id == 1 { in_w = ~in_w }
		in_w = (in_w & ~eb) | (u64(obs_y) << ea)
		kv := holo.Holo_Vec{0 = sl.mem_word}
		vv := holo.Holo_Vec{0 = in_w}
		bound := holo.holo_bind_gf2(kv, vv)
		rot_b := holo.holo_rot_left_16(bound, rot)
		corr := holo.holo_xnor_dot_prefix(rot_b, kv, 1)
		if nd.role != .PERSISTENT { sl.mem_word = rot_b[0] }
		out.word = rot_b[0]
		out.bit = u8((rot_b[0] >> ea) & 1) ~ (nd.cfg_d & 1)
		out.mag = corr
		out.gate = 1 if corr < 0 else 0
		out.gain = 2 if corr < -16 else 1
		if sc != nil { sc.donor_calls[9] += 1 }

	case .PAL:
		modes := [4]pal.Rule_Mode{.HPP, .BBM, .ROT90, .CRITTERS}
		mode := modes[int(nd.cfg_a) & 3]
		horiz := u32(max(1, min(3, int(nd.cfg_b))))
		seed_w := inp.word if (inp.valid_mask & PORT_MASK_WORD) != 0 else sl.mem_word
		idx := u32((seed_w ~ u64(ea)) & 0x3FF)
		planes, ok := pal.encode_origin(idx, mode, horiz)
		pw := planes[0] if ok else seed_w
		sl.mem_word = pw
		out.word = pw
		out.bit = u8((pw >> ea) & 1) ~ (nd.cfg_d & 1)
		out.mag = i32(pw & 0x7F) - 64
		out.gate = 1 if ok else 0
		if sc != nil { sc.donor_calls[10] += 1 }

	case .WV:
		sig_in := (inp.mag if (inp.valid_mask & PORT_MASK_MAG) != 0 else 0) + (16 if obs_y == 1 else -16)
		sl.hist[sl.hist_pos & 7] = sig_in
		sl.hist_pos = (sl.hist_pos + 1) & 7
		wb: [8]i64
		for k in 0 ..< 8 { wb[k] = i64(sl.hist[k]) }
		wv.fwht_column(wb[:])
		lo := max(0, min(3, int(nd.cfg_a)))
		hi := max(lo + 1, min(7, int(nd.cfg_b)))
		energy: i64 = 0
		for k in lo ..= hi { energy += abs(wb[k]) }
		th := max(4, int(nd.cfg_c) * 4)
		out.mag = i32(min(i64(2047), energy))
		out.bit = (1 if wb[0] >= 0 else 0) ~ (nd.cfg_d & 1)
		out.gate = 1 if int(energy) >= th else 0
		out.gain = 2 if int(energy) >= th else 1
		if sc != nil { sc.donor_calls[11] += 1 }
	}

	changed = (out.bit != sl.prev_bit)
	if changed {
		sl.flip_run += 1; sl.same_run = 0
		if sl.flip_run >= 4 { osc = true }
	} else {
		sl.same_run += 1; sl.flip_run = 0
		if sl.same_run == 8 { conv = true }
	}
	divg = (abs(out.mag) >= 2000)
	sl.prev_bit = out.bit
	sl.last_mag = out.mag
	sl.last_gain = max(1, out.gain)
	sl.last_gate = out.gate
	return out, changed, osc, conv, divg
}

mb4_adapt_step :: proc "contextless" (
	rt: ^Mb4_Runtime, addr, ctx_id, obs_y, pred: u8, sc: ^Mb4_Scores, lesion_node: int = -1,
) {
	n := int(rt.graph.n_nodes)
	m := int(rt.graph.n_edges)
	cur := int(rt.delay_cursor) % MAX_DELAY
	in_ports: [MAX_NODES]Mb4_Port_Val

	// 1. Pop delayed signals scheduled for this tick
	for e in 0 ..< m {
		ed := rt.graph.edges[e]
		di := int(ed.dst)
		if di >= n { continue }
		if rt.edge_valid[e][cur] != 0 {
			mb4_accum_port(&in_ports[di], rt.edge_buf[e][cur], ed.port_kind, ed.weight)
			rt.edge_valid[e][cur] = 0
			if sc != nil { sc.delayed_delivered += 1; sc.edges_delivered += 1 }
		}
	}

	// 2. Execute each instance & route outgoing typed signals
	for i in 0 ..< n {
		if sc != nil && in_ports[i].valid_mask != 0 { sc.edges_consumed += 1 }
		out, ch, osc, conv, divg := mb4_adapt_node(rt, i, addr, ctx_id, obs_y, in_ports[i], sc)
		if sc != nil {
			if ch { sc.state_changes += 1 }
			if osc { sc.oscillations += 1 }
			if conv { sc.convergences += 1 }
			if divg { sc.divergences += 1 }
		}
		if i == lesion_node { out = {} }
		rt.out_ports[i] = out
		for e in 0 ..< m {
			ed := rt.graph.edges[e]
			if int(ed.src) != i { continue }
			di := int(ed.dst)
			if di >= n { continue }
			if ed.cond_gate == 1 && ((out.valid_mask & PORT_MASK_GATE) == 0 || out.gate == 0) {
				if sc != nil { sc.gated_skipped += 1 }; continue
			}
			if ed.cond_gate == 2 && ((out.valid_mask & PORT_MASK_GATE) != 0 && out.gate != 0) {
				if sc != nil { sc.gated_skipped += 1 }; continue
			}
			if ed.delay == 0 && di > i {
				mb4_accum_port(&in_ports[di], out, ed.port_kind, ed.weight)
				if sc != nil { sc.edges_delivered += 1 }
			} else {
				d := max(1, min(MAX_DELAY - 1, int(ed.delay)))
				slot := (cur + d) % MAX_DELAY
				rt.edge_buf[e][slot] = out
				rt.edge_valid[e][slot] = 1
			}
		}
	}

	rt.last_pred = pred
	rt.last_err = 1 if (pred != obs_y) else 0
	rt.last_y = obs_y
	rt.delay_cursor = u8((cur + 1) % MAX_DELAY)
	rt.tick += 1
}

// ============================================================================
// 14 EXPANDED HABITATS (T_PH = 256 ticks/habitat = 4x avg hits per address!)
// ============================================================================
mb4_eval_graph :: proc "contextless" (
	g: ^Mb4_Graph, seed_base: u64, seeds: int, addr_space: u8 = 64, lesion_node: int = -1,
	pred_log: ^[1024]u8 = nil,
) -> (sc: Mb4_Scores, end_hash: u64) {
	ph_ok: [NUM_HABITATS]u64
	ph_n:  [NUM_HABITATS]u64
	tot_ok, tot_n: u64
	T_PH :: 256
	as := u64(max(8, min(64, int(addr_space))))

	for si in 0 ..< seeds {
		rng := mb4_rng_init(seed_base + u64(si) * 1009)
		law_a := mb4_rng_u64(&rng)
		law_b := ~law_a
		law_c := mb4_rng_u64(&rng)
		law_d := law_a
		// Structured low-degree Walsh law
		law_w := u64(0xAAAA_AAAA_AAAA_AAAA) ~ u64(0xF0F0_F0F0_F0F0_F0F0)

		rt: Mb4_Runtime
		scratch: Mb4_Query_Scratch
		mb4_runtime_init(&rt, g, seed_base + u64(si) * 313)
		burst_left := 0
		prev_pred: u8 = 0
		prev_y: u8 = 0

		for tick in 0 ..< (T_PH * NUM_HABITATS) {
			ph := tick / T_PH
			law := law_a
			ctx_id: u8 = 0
			noisy := false
			addr := u8(mb4_rng_range(&rng, as))
			true_y := u8((law >> addr) & 1)

			switch ph {
			case 0: law = law_a; noisy = mb4_rng_range(&rng, 100) < 5      // H0 Virgin acquisition
			case 1: law = law_a; noisy = mb4_rng_range(&rng, 100) < 5      // H1 Stable unfamiliar
			case 2: law = law_b; noisy = mb4_rng_range(&rng, 100) < 5      // H2 Abrupt flip
			case 3:                                                         // H3 Gradual drift
				if (tick & 15) == 0 { law_d ~= (u64(1) << u8((tick >> 4) & 63)) }
				law = law_d; noisy = mb4_rng_range(&rng, 100) < 5
			case 4: law = law_a; noisy = mb4_rng_range(&rng, 100) < 5      // H4 Recurring A
			case 5: law = law_a; noisy = mb4_rng_range(&rng, 100) < 15     // H5 Indep noise 15%
			case 6:                                                         // H6 Correlated Markov burst
				law = law_a
				if burst_left > 0 { noisy = true; burst_left -= 1 }
				else if mb4_rng_range(&rng, 100) < 4 { burst_left = int(12 + mb4_rng_range(&rng, 20)); noisy = true }
			case 7:                                                         // H7 APATE adversarial alternating interference
				law = law_a if ((tick & 3) != 3) else law_b
			case 8:                                                         // H8 Contextual MT (observable)
				ctx_id = u8(tick & 1)
				law = law_a if ctx_id == 0 else law_b
				noisy = mb4_rng_range(&rng, 100) < 5
			case 9:                                                         // H9 Hidden-context MT
				law = law_a if (tick & 1) == 0 else law_c
				noisy = mb4_rng_range(&rng, 100) < 5
			case 10:                                                        // H10 Compositional parity (x0^x1^x2)
				law = law_a
				true_y = ((addr & 1) ~ ((addr >> 1) & 1) ~ ((addr >> 2) & 1))
			case 11:                                                        // H11 Temporal lag dependency (y_t = y_{t-1})
				true_y = prev_y
			case 12:                                                        // H12 Structured low-degree Walsh law
				law = law_w
				noisy = mb4_rng_range(&rng, 100) < 5
			case 13:                                                        // H13 Long retention & reacquisition of A
				law = law_a
				noisy = mb4_rng_range(&rng, 100) < 5
			}
			if ph != 10 && ph != 11 {
				true_y = u8((law >> addr) & 1)
			}
			obs_y := true_y ~ (1 if noisy else 0)

			// 1. PURE READ-ONLY QUERY AT CURRENT (addr, ctx_id)!
			pred := mb4_query_pre(&rt, addr, ctx_id, &scratch, lesion_node)
			if pred_log != nil && si == 0 && tick < 1024 { pred_log[tick] = pred }
			if pred != prev_pred { sc.readout_flips += 1 }
			prev_pred = pred
			if pred == true_y { tot_ok += 1; ph_ok[ph] += 1 }
			tot_n += 1; ph_n[ph] += 1; sc.ticks_run += 1

			// 2. ADAPTATION TRANSACTION
			mb4_adapt_step(&rt, addr, ctx_id, obs_y, pred, &sc, lesion_node)
			prev_y = true_y
		}
		end_hash = mb4_mix64(end_hash, rt.slots[0].lst_cell.lut ~ rt.slots[0].qst3_state.code[0] ~ rt.slots[0].mem_word ~ u64(rt.slots[0].sg2_sp.cnt))
	}

	sc.overall_pm = int((tot_ok * 1000) / max(tot_n, 1))
	for ph in 0 ..< NUM_HABITATS {
		sc.hab_pm[ph] = int((ph_ok[ph] * 1000) / max(ph_n[ph], 1))
	}
	return sc, end_hash
}

// Paired causal intervention ladder for retained champions
mb4_causal_verify :: proc "contextless" (g: ^Mb4_Graph, seed_base: u64, seeds: int) -> Mb4_Causal_Report {
	rep: Mb4_Causal_Report
	rep.total_nodes = int(g.n_nodes)
	base_log: [1024]u8
	base_sc, base_h := mb4_eval_graph(g, seed_base, seeds, 64, -1, &base_log)
	rep.baseline_pm = base_sc.overall_pm

	for i in 0 ..< int(g.n_nodes) {
		l_log: [1024]u8
		l_sc, l_h := mb4_eval_graph(g, seed_base, seeds, 64, i, &l_log)
		flips: u64 = 0
		for t in 0 ..< 1024 { if l_log[t] != base_log[t] { flips += 1 } }
		d := base_sc.overall_pm - l_sc.overall_pm // positive = node HELPED!
		rep.deltas_pm[i] = d
		rep.pred_flips[i] = flips
		rep.state_diffs[i] = (l_h != base_h)
		if l_h != base_h { rep.state_changing_nodes += 1 }
		if flips > 0 { rep.pred_changing_nodes += 1 }
		if d > 0 { rep.beneficial_nodes += 1 }
		else if d < 0 { rep.harmful_nodes += 1 }
		if d > rep.max_benefit_pm { rep.max_benefit_pm = d }
	}
	return rep
}

// ============================================================================
// Seeded Motifs, Random Valid Graphs & 16-Operator Mutation Engine
// (includes true subgraph duplication preserving internal edges!)
// ============================================================================
mb4_make_single_donor :: proc "contextless" (k: Mb4_Tile_Kind) -> Mb4_Graph {
	g: Mb4_Graph
	g.n_nodes = 1
	g.next_inst_id = 1
	g.nodes[0] = Mb4_Node{
		instance_id = 0, tile_kind = k, role = .FAST_ADAPT, act_mode = .ALWAYS,
		ret_policy = .PRESERVE, subgraph_id = 0, share_group = 0, state_slot = 0,
		period = 1, cfg_a = 2, cfg_b = 0, cfg_c = 4, cfg_d = 0, is_output = 1,
	}
	return g
}

mb4_random_node :: proc "contextless" (rng: ^Mb4_Rng, id: u16, slot: u8) -> Mb4_Node {
	periods := [5]u8{1, 2, 4, 8, 16}
	return Mb4_Node{
		instance_id = id,
		tile_kind   = Mb4_Tile_Kind(mb4_rng_range(rng, NUM_DONORS)),
		role        = Mb4_Role(mb4_rng_range(rng, 6)),
		act_mode    = Mb4_Act_Mode(mb4_rng_range(rng, 4)),
		ret_policy  = Mb4_Ret_Policy(mb4_rng_range(rng, 3)),
		subgraph_id = u8(mb4_rng_range(rng, MAX_SUBGRAPHS)),
		share_group = 0,
		state_slot  = slot,
		period      = periods[mb4_rng_range(rng, 5)],
		cfg_a       = i16(mb4_rng_range(rng, 6)),
		cfg_b       = i16(mb4_rng_range(rng, 8)),
		cfg_c       = i16(1 + mb4_rng_range(rng, 16)),
		cfg_d       = u8(mb4_rng_range(rng, 2)),
		is_output   = 0,
	}
}

mb4_random_compat_edge :: proc "contextless" (rng: ^Mb4_Rng, id: u16, g: ^Mb4_Graph) -> Mb4_Edge {
	n := int(g.n_nodes)
	s := u8(mb4_rng_range(rng, u64(n)))
	d := u8(mb4_rng_range(rng, u64(n)))
	mask := mb4_tile_out_ports(g.nodes[s].tile_kind)
	pk := Mb4_Port_Kind.BIT
	for _ in 0 ..< 8 {
		cand := Mb4_Port_Kind(mb4_rng_range(rng, 5))
		if (mask & mb4_port_bit(cand)) != 0 { pk = cand; break }
	}
	w := i8(1) if mb4_rng_range(rng, 2) == 0 else i8(-1)
	dl := u8(mb4_rng_range(rng, 5))
	return Mb4_Edge{
		edge_id = id, src = s, dst = d, port_kind = pk, delay = dl, weight = w,
		is_feedback = 1 if (s >= d || dl > 0) else 0,
		cond_gate = u8(mb4_rng_range(rng, 3)),
	}
}

mb4_random_graph :: proc "contextless" (rng: ^Mb4_Rng) -> Mb4_Graph {
	g: Mb4_Graph
	mode := mb4_rng_range(rng, 4)
	if mode == 0 {
		// Competent motif seed: fast LST + slow LST/QST3/SG2 + regulator (HM/CRD/ACT)
		g.n_nodes = 4
		g.nodes[0] = Mb4_Node{instance_id = 0, tile_kind = .LST,  role = .FAST_ADAPT, act_mode = .ALWAYS, period = 1, subgraph_id = 1, state_slot = 0, cfg_a = 2, is_output = 1}
		g.nodes[1] = Mb4_Node{instance_id = 1, tile_kind = .SG2 if mb4_rng_range(rng, 2) == 0 else .QST3, role = .PERSISTENT, act_mode = .ALWAYS, period = u8(1 if mb4_rng_range(rng, 2) == 0 else 2), subgraph_id = 1, state_slot = 1, cfg_a = 1, is_output = 1}
		g.nodes[2] = Mb4_Node{instance_id = 2, tile_kind = .HM if mb4_rng_range(rng, 2) == 0 else .ACT, role = .REGULATOR, act_mode = .ALWAYS, period = 1, subgraph_id = 2, state_slot = 2, cfg_a = 2, cfg_b = 2, cfg_c = 4, is_output = 0}
		g.nodes[3] = mb4_random_node(rng, 3, 3); g.nodes[3].subgraph_id = 2
		g.next_inst_id = 4
		g.edges[0] = Mb4_Edge{edge_id = 0, src = 0, dst = 2, port_kind = .MAG, delay = 0, weight = 1}
		g.edges[1] = Mb4_Edge{edge_id = 1, src = 2, dst = 0, port_kind = .GAIN, delay = 1, weight = 1, is_feedback = 1}
		g.edges[2] = Mb4_Edge{edge_id = 2, src = 2, dst = 1, port_kind = .GATE, delay = 1, weight = 1, is_feedback = 1}
		g.edges[3] = Mb4_Edge{edge_id = 3, src = 1, dst = 3, port_kind = .MAG, delay = 0, weight = 1}
		g.n_edges = 4
		g.next_edge_id = 4
		return g
	}
	n := int(3 + mb4_rng_range(rng, 10))
	g.n_nodes = u8(n)
	for i in 0 ..< n {
		g.nodes[i] = mb4_random_node(rng, g.next_inst_id, u8(i))
		g.next_inst_id += 1
	}
	g.nodes[0].is_output = 1
	if n >= 2 && mb4_rng_range(rng, 2) == 0 { g.nodes[n - 1].is_output = 1 }
	m := int(n + int(mb4_rng_range(rng, u64(min(MAX_EDGES - n, n * 2)))))
	g.n_edges = u8(min(MAX_EDGES, m))
	for e in 0 ..< int(g.n_edges) {
		g.edges[e] = mb4_random_compat_edge(rng, g.next_edge_id, &g)
		g.next_edge_id += 1
	}
	return g
}

// True subgraph duplication preserving internal edges, ports, delays & configs!
mb4_duplicate_subgraph :: proc "contextless" (g: ^Mb4_Graph, src_sg: u8, dst_sg: u8) -> bool {
	n := int(g.n_nodes); m := int(g.n_edges)
	remap: [MAX_NODES]int
	for i in 0 ..< MAX_NODES { remap[i] = -1 }
	added := 0
	for i in 0 ..< n {
		if g.nodes[i].subgraph_id != src_sg { continue }
		if n + added >= MAX_NODES { break }
		nd := g.nodes[i]
		nd.instance_id = g.next_inst_id; g.next_inst_id += 1
		nd.subgraph_id = dst_sg
		nd.state_slot = u8(n + added)
		nd.share_group = 0
		g.nodes[n + added] = nd
		remap[i] = n + added
		added += 1
	}
	if added == 0 { return false }
	g.n_nodes = u8(n + added)
	for e in 0 ..< m {
		ed := g.edges[e]
		ns := remap[ed.src]; nd := remap[ed.dst]
		if ns >= 0 && nd >= 0 && int(g.n_edges) < MAX_EDGES {
			ne := ed
			ne.edge_id = g.next_edge_id; g.next_edge_id += 1
			ne.src = u8(ns); ne.dst = u8(nd)
			g.edges[g.n_edges] = ne
			g.n_edges += 1
		}
	}
	return true
}

mb4_mutate_graph :: proc "contextless" (base: ^Mb4_Graph, rng: ^Mb4_Rng) -> Mb4_Graph {
	g := base^
	n := int(g.n_nodes); m := int(g.n_edges)
	if n == 0 { return g }

	switch mb4_rng_range(rng, 16) {
	case 0: // Instance duplication
		if n < MAX_NODES {
			src := int(mb4_rng_range(rng, u64(n)))
			nd := g.nodes[src]
			nd.instance_id = g.next_inst_id; g.next_inst_id += 1
			nd.state_slot = u8(n); nd.share_group = 0
			g.nodes[n] = nd; g.n_nodes += 1
		}
	case 1: // Specialization
		i := int(mb4_rng_range(rng, u64(n)))
		g.nodes[i].role = Mb4_Role(mb4_rng_range(rng, 6))
		g.nodes[i].act_mode = Mb4_Act_Mode(mb4_rng_range(rng, 4))
		g.nodes[i].ret_policy = Mb4_Ret_Policy(mb4_rng_range(rng, 3))
	case 2: // Config mutation
		i := int(mb4_rng_range(rng, u64(n)))
		g.nodes[i].cfg_a = i16(mb4_rng_range(rng, 6))
		g.nodes[i].cfg_b = i16(mb4_rng_range(rng, 8))
		g.nodes[i].cfg_c = i16(1 + mb4_rng_range(rng, 16))
		g.nodes[i].cfg_d ~= u8(mb4_rng_range(rng, 2))
	case 3: // State isolation
		i := int(mb4_rng_range(rng, u64(n)))
		g.nodes[i].state_slot = u8(i); g.nodes[i].share_group = 0
	case 4: // Tile replacement (preserves port validity!)
		i := int(mb4_rng_range(rng, u64(n)))
		cand := Mb4_Tile_Kind(mb4_rng_range(rng, NUM_DONORS))
		g.nodes[i].tile_kind = cand; g.nodes[i].state_slot = u8(i); g.nodes[i].share_group = 0
		for e in 0 ..< m {
			if int(g.edges[e].src) == i && !mb4_edge_port_compatible(cand, g.edges[e].port_kind) {
				g.edges[e].port_kind = .BIT
			}
		}
	case 5: // Validated state-sharing mutation
		if n >= 2 {
			a := int(mb4_rng_range(rng, u64(n)))
			b := int(mb4_rng_range(rng, u64(n)))
			if a != b && g.nodes[a].tile_kind == g.nodes[b].tile_kind {
				if g.nodes[b].share_group == 0 {
					grp := u8(1 + mb4_rng_range(rng, MAX_SHARE_GROUPS - 1))
					g.nodes[a].share_group = grp; g.nodes[b].share_group = grp
					g.nodes[b].state_slot = g.nodes[a].state_slot
				} else {
					g.nodes[b].share_group = 0; g.nodes[b].state_slot = u8(b)
				}
			}
		}
	case 6: // Connection duplication (parallel multigraph edge)
		if m > 0 && m < MAX_EDGES {
			ed := g.edges[mb4_rng_range(rng, u64(m))]
			ed.edge_id = g.next_edge_id; g.next_edge_id += 1
			ed.delay = u8((int(ed.delay) + 1) % MAX_DELAY)
			g.edges[m] = ed; g.n_edges += 1
		}
	case 7: // Connection redirection
		if m > 0 {
			e := int(mb4_rng_range(rng, u64(m)))
			ns := u8(mb4_rng_range(rng, u64(n)))
			nd := u8(mb4_rng_range(rng, u64(n)))
			g.edges[e].src = ns; g.edges[e].dst = nd
			if !mb4_edge_port_compatible(g.nodes[ns].tile_kind, g.edges[e].port_kind) {
				g.edges[e].port_kind = .BIT
			}
			g.edges[e].is_feedback = 1 if (ns >= nd || g.edges[e].delay > 0) else 0
		}
	case 8: // Port reassignment
		if m > 0 {
			e := int(mb4_rng_range(rng, u64(m)))
			pk := Mb4_Port_Kind(mb4_rng_range(rng, 5))
			if mb4_edge_port_compatible(g.nodes[g.edges[e].src].tile_kind, pk) {
				g.edges[e].port_kind = pk
			}
			g.edges[e].cond_gate = u8(mb4_rng_range(rng, 3))
		}
	case 9: // Feedback insertion / removal
		if m < MAX_EDGES && mb4_rng_range(rng, 2) == 0 {
			ed := mb4_random_compat_edge(rng, g.next_edge_id, &g)
			ed.delay = u8(1 + mb4_rng_range(rng, 4))
			ed.is_feedback = 1
			g.next_edge_id += 1; g.edges[m] = ed; g.n_edges += 1
		} else if m > 1 {
			g.n_edges -= 1
		}
	case 10: // Delay mutation
		if m > 0 {
			e := int(mb4_rng_range(rng, u64(m)))
			g.edges[e].delay = u8(mb4_rng_range(rng, MAX_DELAY))
			g.edges[e].is_feedback = 1 if (g.edges[e].src >= g.edges[e].dst || g.edges[e].delay > 0) else 0
		}
	case 11: // Timescale mutation
		periods := [5]u8{1, 2, 4, 8, 16}
		i := int(mb4_rng_range(rng, u64(n)))
		g.nodes[i].period = periods[mb4_rng_range(rng, 5)]
	case 12: // True subgraph duplication preserving internal edges!
		_ = mb4_duplicate_subgraph(&g, u8(mb4_rng_range(rng, MAX_SUBGRAPHS)), u8(1 + mb4_rng_range(rng, MAX_SUBGRAPHS - 1)))
	case 13: // Subgraph reassignment
		i := int(mb4_rng_range(rng, u64(n)))
		g.nodes[i].subgraph_id = u8(mb4_rng_range(rng, MAX_SUBGRAPHS))
	case 14: // Readout mask toggle
		i := int(mb4_rng_range(rng, u64(n)))
		g.nodes[i].is_output ~= 1
		has_out := false
		for j in 0 ..< n { if g.nodes[j].is_output != 0 { has_out = true } }
		if !has_out { g.nodes[0].is_output = 1 }
	case 15: // Instance removal (keep >= 1 node)
		if n > 2 {
			rm := n - 1
			nm := 0
			for e in 0 ..< m {
				if int(g.edges[e].src) != rm && int(g.edges[e].dst) != rm {
					g.edges[nm] = g.edges[e]; nm += 1
				}
			}
			g.n_edges = u8(nm)
			g.n_nodes = u8(rm)
		}
	}
	return g
}

Mb4_Champion :: struct {
	role  : string,
	graph : Mb4_Graph,
	topo  : Mb4_Topology_Stats,
	score : Mb4_Scores,
}

Mb4_Arena_Stats :: struct {
	graphs_eval          : u64,
	rejected_invalid     : u64,
	total_ticks          : u64,
	donor_calls          : [NUM_DONORS]u64,
	multi_inst_same_tile : u64,
	self_recurrent       : u64,
	nontrivial_sccs      : u64,
	multi_timescale      : u64,
	hierarchical         : u64,
	shared_state         : u64,
	max_nodes_seen       : int,
	max_edges_seen       : int,
	max_same_kind_seen   : int,
	elapsed_ms           : u64,
	ticks_per_sec        : u64,
	champions            : [6]Mb4_Champion,
}

mb4_run_crucible :: proc(duration_s: u64, stats: ^Mb4_Arena_Stats) {
	t0 := time.tick_now()
	target_ns := i64(duration_s) * 1_000_000_000
	rng := mb4_rng_init(0x2026_1224_A004)

	stats.champions = [6]Mb4_Champion{
		{role = "Best_Overall"},
		{role = "Best_Abrupt_H2"},
		{role = "Best_APATE_H7"},
		{role = "Best_ContextMT_H8"},
		{role = "Best_Structured_H12"},
		{role = "Best_Retention_H13"},
	}

	elite := mb4_random_graph(&rng)
	g_eval, t_eval: u64

	for {
		g := mb4_random_graph(&rng) if (g_eval & 1) == 0 else mb4_mutate_graph(&elite, &rng)
		if mb4_validate_graph(&g) != .OK {
			stats.rejected_invalid += 1
			continue
		}
		tp := mb4_analyze_topology(&g)
		sc, _ := mb4_eval_graph(&g, 0x4000_0000 + (g_eval & 0xFF) * 17, 1, 64, -1, nil)
		g_eval += 1
		t_eval += sc.ticks_run

		for d in 0 ..< NUM_DONORS { stats.donor_calls[d] += sc.donor_calls[d] }
		if tp.has_multi_inst { stats.multi_inst_same_tile += 1 }
		if tp.n_self_loops > 0 { stats.self_recurrent += 1 }
		if tp.n_nontrivial_sccs > 0 { stats.nontrivial_sccs += 1 }
		if tp.n_distinct_periods >= 2 { stats.multi_timescale += 1 }
		if tp.n_subgraphs >= 2 { stats.hierarchical += 1 }
		if tp.n_shared_instances >= 2 { stats.shared_state += 1 }
		if tp.n_nodes > stats.max_nodes_seen { stats.max_nodes_seen = tp.n_nodes }
		if tp.n_edges > stats.max_edges_seen { stats.max_edges_seen = tp.n_edges }
		if tp.max_same_kind > stats.max_same_kind_seen { stats.max_same_kind_seen = tp.max_same_kind }

		if sc.overall_pm > stats.champions[0].score.overall_pm {
			stats.champions[0] = {role = "Best_Overall", graph = g, topo = tp, score = sc}
			elite = g
		}
		if sc.hab_pm[2] > stats.champions[1].score.hab_pm[2] {
			stats.champions[1] = {role = "Best_Abrupt_H2", graph = g, topo = tp, score = sc}
		}
		if sc.hab_pm[7] > stats.champions[2].score.hab_pm[7] {
			stats.champions[2] = {role = "Best_APATE_H7", graph = g, topo = tp, score = sc}
		}
		if sc.hab_pm[8] > stats.champions[3].score.hab_pm[8] {
			stats.champions[3] = {role = "Best_ContextMT_H8", graph = g, topo = tp, score = sc}
		}
		if sc.hab_pm[12] > stats.champions[4].score.hab_pm[12] {
			stats.champions[4] = {role = "Best_Structured_H12", graph = g, topo = tp, score = sc}
		}
		if sc.hab_pm[13] > stats.champions[5].score.hab_pm[13] {
			stats.champions[5] = {role = "Best_Retention_H13", graph = g, topo = tp, score = sc}
		}

		if (g_eval & 31) == 0 {
			if i64(time.duration_nanoseconds(time.tick_since(t0))) >= target_ns {
				break
			}
		}
	}

	ms := u64(time.duration_milliseconds(time.tick_since(t0)))
	stats.graphs_eval = g_eval
	stats.total_ticks = t_eval
	stats.elapsed_ms = ms
	stats.ticks_per_sec = (t_eval * 1000) / max(ms, 1)
}
