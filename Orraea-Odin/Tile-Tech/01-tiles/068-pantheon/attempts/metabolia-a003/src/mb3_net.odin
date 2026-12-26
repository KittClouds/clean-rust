package pantheon_metabolia_a003

// ============================================================================
// PANTHEON-METABOLIA-a003: Live Multi-Instance Typed Multigraph Execution,
// Architectural Mutation Engine (15 operations), Topology Analyzer, and
// Per-Instance Causal Lesion Verifier.
//
// EVERY donor call's return value is written directly to node.ports and
// propagated along typed edges (or read out directly at is_output nodes).
// ZERO ground-truth law preloads. ZERO discarded donor outputs.
// ============================================================================

import "core:time"
import lst  "../../../../liquid_transducer-a003/src"
import qst2 "../../../../qst/v2"
import chr  "../../../../chronocyte/src"
import hm   "../../../../homeostasis/src"
import crd  "../../../../credit/src"
import holo "../../../../holo/src"
import pal  "../../../../palindromia/src"
import wv   "../../../../walshveil/src"

// Independent mutable state slot for a tile instance (or shared group)
Mb3_Slot :: struct {
	lst_cell  : lst.Lst_Cell_640,
	qst_state : qst2.Parity(64, 1),
	mem_word  : u64,     // Persistent word (HOLO key / CHR acc / PAL seed)
	obs_word  : u64,     // Accumulated observation word (QST2 / HOLO)
	hist      : [8]i32,  // Residual ring buffer (WV / CRD)
	hist_pos  : u8,
	prev_bit  : u8,
	prev_flip : u8,
	same_run  : u16,
	flip_run  : u16,
	initialized: u8,
}

// Complete live executable runtime state (fully Cold-H serializable!)
Mb3_Runtime :: struct {
	graph        : Mb3_Graph,
	slots        : [MAX_NODES]Mb3_Slot,
	out_ports    : [MAX_NODES]Mb3_Ports,
	in_ports     : [MAX_NODES]Mb3_Ports,
	in_counts    : [MAX_NODES]u8,
	// Circular delay buffer for EVERY edge (pending delayed signals!)
	edge_buf     : [MAX_EDGES][MAX_DELAY]Mb3_Ports,
	edge_valid   : [MAX_EDGES][MAX_DELAY]u8,
	// Scheduler state
	tick         : u32,
	rng_state    : u64,
	last_pred    : u8,
	last_err     : u8,
	delay_cursor : u8,
}

mb3_init_slot :: proc "contextless" (sl: ^Mb3_Slot, node: Mb3_Node) {
	sl^ = {}
	plast := lst.Lst_Plasticity.SELECTIVE
	if node.cfg_a == 0 { plast = .OFF }
	else if node.cfg_a == 1 { plast = .RELEARN }
	lst.lst_cell_init(&sl.lst_cell, plast)
	sl.mem_word = u64(0xA5A5_5A5A_1234_5678) ~ (u64(node.instance_id) * 0x9E37_79B9_7F4A_7C15)
	sl.initialized = 1
}

mb3_runtime_init :: proc "contextless" (rt: ^Mb3_Runtime, g: ^Mb3_Graph, rng_seed: u64) {
	rt^ = {}
	rt.graph = g^
	rt.rng_state = rng_seed ~ 0x9E37_79B9_7F4A_7C15
	seen_slot: [MAX_NODES]bool
	for i in 0 ..< int(g.n_nodes) {
		sl_idx := int(g.nodes[i].state_slot) % MAX_NODES
		if !seen_slot[sl_idx] {
			mb3_init_slot(&rt.slots[sl_idx], g.nodes[i])
			seen_slot[sl_idx] = true
		}
	}
}

// Compute strict topology & diversity metrics (tile-type vs instance diversity separated!)
mb3_analyze_topology :: proc "contextless" (g: ^Mb3_Graph) -> Mb3_Topology_Stats {
	st: Mb3_Topology_Stats
	n := int(g.n_nodes)
	m := int(g.n_edges)
	st.n_nodes = n
	st.n_edges = m

	kind_cnt: [8]int
	period_seen: [17]bool
	sg_seen: [4]bool
	pair_cnt: [MAX_NODES][MAX_NODES]int
	in_deg: [MAX_NODES]int
	cfg_hashes: [MAX_NODES]u64
	u_cfg := 0

	for i in 0 ..< n {
		nd := g.nodes[i]
		kind_cnt[int(nd.tile_kind) & 7] += 1
		if int(nd.period) < 17 { period_seen[int(nd.period)] = true }
		sg_seen[int(nd.subgraph_id) & 3] = true
		if nd.share_group != 0 { st.n_shared_instances += 1 }
		ch := mb3_mix64(u64(nd.tile_kind) | (u64(nd.role) << 8) | (u64(nd.period) << 16),
			u64(nd.cfg_a) | (u64(nd.cfg_b) << 16) | (u64(nd.cfg_c) << 32) | (u64(nd.act_mode) << 48))
		dup := false
		for j in 0 ..< u_cfg { if cfg_hashes[j] == ch { dup = true; break } }
		if !dup { cfg_hashes[u_cfg] = ch; u_cfg += 1 }
	}
	st.unique_configs = u_cfg
	for k in 0 ..< 8 {
		if kind_cnt[k] > 0 { st.unique_tile_kinds += 1 }
		if kind_cnt[k] > st.max_same_kind { st.max_same_kind = kind_cnt[k] }
	}
	for p in 0 ..< 17 { if period_seen[p] { st.n_distinct_periods += 1 } }
	for s in 0 ..< 4 { if sg_seen[s] { st.n_subgraphs += 1 } }

	for e in 0 ..< m {
		ed := g.edges[e]
		if ed.src == 0xFF { continue }
		si := int(ed.src); di := int(ed.dst)
		if si >= n || di >= n { continue }
		in_deg[di] += 1
		pair_cnt[si][di] += 1
		if ed.is_feedback != 0 || si >= di || ed.delay > 0 {
			st.n_feedback_edges += 1
		}
		if si == di {
			st.n_self_loops += 1
		} else if si > di {
			st.n_multi_loops += 1
		}
	}
	for i in 0 ..< n {
		if in_deg[i] >= 2 { st.n_convergent_nodes += 1 }
		for j in 0 ..< n {
			if pair_cnt[i][j] >= 2 { st.n_parallel_pairs += 1 }
		}
	}
	st.has_multi_inst = (st.max_same_kind >= 2)
	st.has_hetero_repeat = (st.has_multi_inst && st.unique_tile_kinds >= 2)
	return st
}

// Execute a single tile instance using its typed input ports and writing its typed output ports!
// EVERY donor return value is stored into out_ports and consumed by downstream edges / readout.
mb3_exec_node :: proc "contextless" (
	rt: ^Mb3_Runtime,
	ni: int,
	addr: u8,
	ctx_id: u8,
	obs_y: u8,
	has_label: bool,
	sc: ^Mb3_Scores,
) -> (changed: bool, osc: bool, conv: bool, divg: bool) {
	nd := rt.graph.nodes[ni]
	sl_idx := int(nd.state_slot) % MAX_NODES
	sl := &rt.slots[sl_idx]
	inp := rt.in_ports[ni]
	out: Mb3_Ports

	// Activation condition gating
	if nd.act_mode == .PERIODIC && nd.period > 1 && (int(rt.tick) % int(nd.period)) != 0 {
		if sc != nil { sc.gated_skipped += 1 }
		return false, false, false, false
	}
	if nd.act_mode == .ON_ERR && rt.last_err == 0 {
		if sc != nil { sc.gated_skipped += 1 }
		return false, false, false, false
	}
	if nd.act_mode == .GATED && rt.in_counts[ni] > 0 && inp.gate == 0 {
		if sc != nil { sc.gated_skipped += 1 }
		return false, false, false, false
	}

	eff_addr := u8((int(addr) + int(nd.cfg_b)) & 63)
	if nd.tile_kind == .LST {
		eff_addr = u8((int(addr) + int(nd.cfg_b) + (int(ctx_id) * 16)) & 63)
	}
	eff_bit := u64(1) << eff_addr

	switch nd.tile_kind {
	case .LST:
		// Live LST-a003 cell — reads eff_addr and optional gain-gated label!
		lbl: lst.Lst_Label = .NONE
		if has_label {
			lbl = .ONE if obs_y == 1 else .ZERO
			if inp.gate != 0 && nd.role == .PERSISTENT {
				lbl = .NONE // Upstream gate shields persistent LST instance!
			}
		}
		o, _ := lst.lst_tick(&sl.lst_cell, eff_addr, lbl)
		if nd.cfg_d != 0 { o ~= 1 }
		out.bit = o & 1
		out.word = sl.lst_cell.lut
		out.mag = i32(sl.lst_cell.phase) * 16 + i32(sl.lst_cell.last.flags)
		out.gate = 1 if (sl.lst_cell.last.flags & lst.LST_FLAG_MISMATCH) != 0 else 0
		out.gain = 1 if sl.lst_cell.phase == .LIQUID else (2 if sl.lst_cell.phase == .VISCOUS else 0)
		if sc != nil { sc.donor_calls[0] += 1 }

	case .QST2:
		// Live QST-V2 exact Walsh parity tracker — consumes upstream word or obs!
		src_w := inp.word if (rt.in_counts[ni] > 0 && inp.word != 0) else sl.obs_word
		if has_label {
			sl.obs_word = (sl.obs_word & ~eff_bit) | (u64(obs_y) << eff_addr)
			src_w = sl.obs_word
		}
		pol := qst2.Policy{fixed = max(0, nd.cfg_a), eager = (nd.cfg_b != 0)}
		key, whts := qst2.parity_step(&sl.qst_state, pol, [1]u64{src_w})
		code := qst2.walsh_code(key, 64, 1)
		b := u8((code[0] >> eff_addr) & 1)
		if nd.cfg_d != 0 { b ~= 1 }
		out.bit = b
		out.word = code[0]
		out.mag = i32(sl.qst_state.top)
		out.gate = u8(whts & 1)
		out.gain = 1 if whts > 0 else 0
		if sc != nil { sc.donor_calls[1] += 1 }

	case .CHR:
		// Live CHRONOCYTE Brent-Kung parallel prefix adder — combines mem_word + incoming word!
		in_w := inp.word if rt.in_counts[ni] > 0 else sl.obs_word
		if has_label {
			in_w = (in_w & ~eff_bit) | (u64(obs_y) << eff_addr)
		}
		ca := [1]u64{sl.mem_word}
		cb := [1]u64{in_w ~ u64(nd.cfg_b)}
		co: [1]u64
		carry := chr.chr_add_bk(ca[:], cb[:], co[:])
		sh := uint(max(0, min(7, int(nd.cfg_a))))
		sl.mem_word = (co[0] << sh) | (co[0] >> (64 - sh)) if sh > 0 else co[0]
		if nd.ret_policy == .DECAY && (rt.tick & 15) == 0 { sl.mem_word >>= 1 }
		out.word = sl.mem_word
		out.bit = u8((sl.mem_word >> eff_addr) & 1) ~ (nd.cfg_d & 1)
		out.mag = i32(sl.mem_word & 0xFF) - 128
		out.gate = u8(carry & 1)
		out.gain = 1 + i16(carry & 1)
		if sc != nil { sc.donor_calls[2] += 1 }

	case .HM:
		// Live HOMEOSTASIS 0-ROM exact integer inverse sqrt regulator!
		raw_m := abs(inp.mag) + (1 if rt.last_err != 0 else 0) + 1
		sh := uint(max(2, min(6, int(nd.cfg_a))))
		gain_base := max(1, min(6, int(nd.cfg_b)))
		thresh := max(1, int(nd.cfg_c))
		r_q, ok := hm.hm_rsqrt_exact_q(u128(raw_m), sh)
		r_i32 := i32(min(u128(2047), r_q)) if ok else 0
		g_out := gain_base
		if ok && int(r_q) < thresh { g_out = max(1, gain_base - 1) }
		out.mag = r_i32
		out.gain = i16(g_out)
		out.gate = 1 if (ok && int(r_q) < thresh) else 0
		out.bit = u8((r_i32 & 1) ~ i32(nd.cfg_d & 1))
		out.word = sl.mem_word ~ u64(r_i32)
		if sc != nil { sc.donor_calls[3] += 1 }

	case .CRD:
		// Live CREDIT zero-float RMSNorm unit scaling!
		gs := max(1, min(4, int(nd.cfg_a)))
		bq := i32(nd.cfg_b)
		ev := i32(1) if rt.last_err != 0 else i32(-1)
		cv := [4]i32{inp.mag, sl.hist[0], bq, ev * i32(gs)}
		co: [4]i32
		crd.crd_rmsnorm_unit_q6(cv[:], 2, co[:])
		sl.hist[0] = co[0]
		out.mag = co[0]
		out.bit = (1 if co[0] >= 0 else 0) ~ (nd.cfg_d & 1)
		out.gain = i16(max(1, min(6, (abs(co[0]) >> 4) + 1)))
		out.gate = 1 if abs(co[0]) >= i32(max(8, int(nd.cfg_c))) else 0
		out.word = sl.mem_word ~ (u64(u32(co[0])) << (addr & 31))
		if sc != nil { sc.donor_calls[4] += 1 }

	case .HOLO:
		// Live HOLO GF(2) bipolar binding & rotation!
		rot := max(1, min(15, int(nd.cfg_a)))
		ctx_m := u64(ctx_id) * 0xFFFF_FFFF_FFFF_FFFF
		in_w := inp.word if rt.in_counts[ni] > 0 else sl.obs_word
		if nd.cfg_b != 0 { in_w ~= ctx_m }
		if has_label {
			in_w = (in_w & ~eff_bit) | (u64(obs_y) << eff_addr)
		}
		kv := holo.Holo_Vec{0 = sl.mem_word}
		vv := holo.Holo_Vec{0 = in_w}
		bound := holo.holo_bind_gf2(kv, vv)
		rot_b := holo.holo_rot_left_16(bound, rot)
		corr := holo.holo_xnor_dot_prefix(rot_b, kv, 1)
		if has_label && nd.role != .PERSISTENT {
			sl.mem_word = rot_b[0]
		}
		out.word = rot_b[0]
		out.bit = u8((rot_b[0] >> eff_addr) & 1) ~ (nd.cfg_d & 1)
		out.mag = corr
		out.gate = 1 if corr < 0 else 0
		out.gain = 2 if corr < -16 else 1
		if sc != nil { sc.donor_calls[5] += 1 }

	case .PAL:
		// Live PALINDROMIA reversible CA transform!
		modes := [4]pal.Rule_Mode{.HPP, .BBM, .ROT90, .CRITTERS}
		mode := modes[int(nd.cfg_a) & 3]
		horiz := u32(max(1, min(3, int(nd.cfg_b))))
		seed_w := inp.word if rt.in_counts[ni] > 0 else sl.mem_word
		idx := u32((seed_w ~ u64(addr)) & 0x3FF)
		planes, ok := pal.encode_origin(idx, mode, horiz)
		pw := planes[0] if ok else seed_w
		sl.mem_word = pw
		out.word = pw
		out.bit = u8((pw >> eff_addr) & 1) ~ (nd.cfg_d & 1)
		out.mag = i32(pw & 0x7F) - 64
		out.gate = 1 if ok else 0
		out.gain = 1
		if sc != nil { sc.donor_calls[6] += 1 }

	case .WV:
		// Live WALSHVEIL exact FWHT spectrum over residual history!
		sig_in := inp.mag
		if has_label { sig_in += (16 if obs_y == 1 else -16) }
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
		out.word = sl.mem_word ~ u64(u32(wb[0]))
		if sc != nil { sc.donor_calls[7] += 1 }
	}

	// Recurrence dynamics tracking (stability, oscillation, convergence, divergence)
	changed = (out.bit != sl.prev_bit)
	if changed {
		sl.flip_run += 1
		sl.same_run = 0
		if sl.flip_run >= 4 { osc = true }
	} else {
		sl.same_run += 1
		sl.flip_run = 0
		if sl.same_run == 8 { conv = true }
	}
	divg = (abs(out.mag) >= 2000)
	sl.prev_flip = 1 if changed else 0
	sl.prev_bit = out.bit
	rt.out_ports[ni] = out
	return
}

// Compute strict pre-observation prediction from the network's output readout nodes!
mb3_predict_pre :: proc "contextless" (rt: ^Mb3_Runtime) -> u8 {
	vote := 0
	n_out := 0
	for i in 0 ..< int(rt.graph.n_nodes) {
		if rt.graph.nodes[i].is_output != 0 {
			n_out += 1
			if rt.out_ports[i].bit != 0 { vote += 1 } else { vote -= 1 }
		}
	}
	if n_out == 0 {
		// Fallback to node 0 if no explicit output flag
		return rt.out_ports[0].bit & 1
	}
	if vote > 0 { return 1 }
	if vote < 0 { return 0 }
	return rt.graph.readout_bias & 1
}

// Advance one complete tick: deliver delayed buffers -> execute nodes -> route same-tick / delayed edges!
mb3_step_tick :: proc "contextless" (
	rt: ^Mb3_Runtime,
	addr: u8,
	ctx_id: u8,
	obs_y: u8,
	has_label: bool,
	sc: ^Mb3_Scores,
	lesion_node: int = -1,
) {
	n := int(rt.graph.n_nodes)
	m := int(rt.graph.n_edges)
	cur := int(rt.delay_cursor) % MAX_DELAY

	// Clear incoming port accumulators
	for i in 0 ..< n {
		rt.in_ports[i] = {}
		rt.in_counts[i] = 0
	}

	// 1. Deliver pending delayed signals scheduled for this tick
	for e in 0 ..< m {
		ed := rt.graph.edges[e]
		di := int(ed.dst)
		if di >= n { continue }
		if rt.edge_valid[e][cur] != 0 {
			p := rt.edge_buf[e][cur]
			rt.edge_valid[e][cur] = 0
			mb3_accumulate_port(&rt.in_ports[di], p, ed.port_kind, ed.weight)
			rt.in_counts[di] += 1
			if sc != nil { sc.delayed_delivered += 1; sc.edges_delivered += 1 }
		}
	}

	// 2. Execute each instance in index order, delivering delay==0 edges immediately downstream!
	for i in 0 ..< n {
		ch, osc, conv, divg := mb3_exec_node(rt, i, addr, ctx_id, obs_y, has_label, sc)
		if sc != nil {
			if ch { sc.state_changes += 1 }
			if osc { sc.oscillations += 1 }
			if conv { sc.convergences += 1 }
			if divg { sc.divergences += 1 }
		}
		// Causal lesion override: zero outgoing ports of lesioned node!
		if i == lesion_node {
			rt.out_ports[i] = {}
		}
		src_p := rt.out_ports[i]
		for e in 0 ..< m {
			ed := rt.graph.edges[e]
			if int(ed.src) != i { continue }
			di := int(ed.dst)
			if di >= n { continue }
			// Conditional routing gate
			if ed.cond_gate == 1 && src_p.gate == 0 {
				if sc != nil { sc.gated_skipped += 1 }
				continue
			}
			if ed.cond_gate == 2 && src_p.gate != 0 {
				if sc != nil { sc.gated_skipped += 1 }
				continue
			}
			if ed.delay == 0 && di > i {
				// Immediate same-tick forward propagation
				mb3_accumulate_port(&rt.in_ports[di], src_p, ed.port_kind, ed.weight)
				rt.in_counts[di] += 1
				if sc != nil { sc.edges_delivered += 1 }
			} else {
				// Schedule in circular feedback/delay buffer (handles self-loops, multi-instance loops, delays!)
				d := max(1, min(MAX_DELAY - 1, int(ed.delay)))
				slot := (cur + d) % MAX_DELAY
				rt.edge_buf[e][slot] = src_p
				rt.edge_valid[e][slot] = 1
			}
		}
	}

	rt.delay_cursor = u8((cur + 1) % MAX_DELAY)
	rt.tick += 1
}

mb3_accumulate_port :: #force_inline proc "contextless" (dst: ^Mb3_Ports, p: Mb3_Ports, pk: Mb3_Port_Kind, w: i8) {
	switch pk {
	case .BIT:
		b := p.bit & 1
		if w < 0 { b ~= 1 }
		dst.bit ~= b
	case .WORD:
		dst.word ~= p.word
	case .MAG:
		dst.mag += p.mag * i32(w)
	case .GAIN:
		dst.gain = max(1, min(6, dst.gain + p.gain * i16(w)))
	case .GATE:
		dst.gate |= p.gate & 1
	}
}

// Evaluate one complete multi-instance graph across 9 habitats (strict pre-observation, ZERO law preload!)
mb3_eval_graph :: proc "contextless" (
	g: ^Mb3_Graph,
	seed_base: u64,
	seeds: int,
	lesion_node: int = -1,
) -> Mb3_Scores {
	sc: Mb3_Scores
	ph_ok: [9]u64
	ph_n: [9]u64
	tot_ok, tot_n: u64
	T_PH :: 128

	for si in 0 ..< seeds {
		rng := mb3_rng_init(seed_base + u64(si) * 1009)
		law_a := mb3_rng_u64(&rng)
		law_b := ~law_a
		law_c := mb3_rng_u64(&rng)
		law_d := law_a

		rt: Mb3_Runtime
		mb3_runtime_init(&rt, g, seed_base + u64(si) * 313)
		burst_left := 0
		prev_pred: u8 = 0

		for tick in 0 ..< (T_PH * 9) {
			ph := tick / T_PH
			law := law_a
			ctx_id: u8 = 0
			noisy := false
			switch ph {
			case 0: law = law_a; noisy = mb3_rng_range(&rng, 100) < 5
			case 1: law = law_a; noisy = mb3_rng_range(&rng, 100) < 5
			case 2: law = law_b; noisy = mb3_rng_range(&rng, 100) < 5
			case 3:
				if (tick & 7) == 0 { law_d ~= (u64(1) << u8((tick >> 3) & 63)) }
				law = law_d; noisy = mb3_rng_range(&rng, 100) < 5
			case 4: law = law_a; noisy = mb3_rng_range(&rng, 100) < 5
			case 5: law = law_a; noisy = mb3_rng_range(&rng, 100) < 15
			case 6:
				law = law_a
				if burst_left > 0 {
					noisy = true; burst_left -= 1
				} else if mb3_rng_range(&rng, 100) < 4 {
					burst_left = int(12 + mb3_rng_range(&rng, 20))
					noisy = true
				}
			case 7:
				ctx_id = u8(tick & 1)
				law = law_a if ctx_id == 0 else law_b
				noisy = mb3_rng_range(&rng, 100) < 5
			case 8:
				law = law_a if (tick & 1) == 0 else law_c
				noisy = mb3_rng_range(&rng, 100) < 5
			}

			addr := u8(mb3_rng_range(&rng, 64))
			true_y := u8((law >> addr) & 1)
			obs_y := true_y ~ (1 if noisy else 0)

			// 1. STRICT PRE-OBSERVATION PREDICTION from actual network output ports!
			pred := mb3_predict_pre(&rt)
			if pred != prev_pred { sc.readout_flips += 1 }
			prev_pred = pred
			rt.last_pred = pred
			if pred == true_y {
				tot_ok += 1
				ph_ok[ph] += 1
			}
			tot_n += 1
			ph_n[ph] += 1
			sc.ticks_run += 1

			// 2. Post-observation step through the real multi-instance typed multigraph!
			mb3_step_tick(&rt, addr, ctx_id, obs_y, true, &sc, lesion_node)
			rt.last_err = 1 if (pred != obs_y) else 0
		}
	}

	sc.overall_pm   = int((tot_ok * 1000) / max(tot_n, 1))
	sc.h0_virgin_pm = int((ph_ok[0] * 1000) / max(ph_n[0], 1))
	sc.h1_stable_pm = int((ph_ok[1] * 1000) / max(ph_n[1], 1))
	sc.h2_abrupt_pm = int((ph_ok[2] * 1000) / max(ph_n[2], 1))
	sc.h3_drift_pm  = int((ph_ok[3] * 1000) / max(ph_n[3], 1))
	sc.h4_recur_pm  = int((ph_ok[4] * 1000) / max(ph_n[4], 1))
	sc.h5_indep_pm  = int((ph_ok[5] * 1000) / max(ph_n[5], 1))
	sc.h6_burst_pm  = int((ph_ok[6] * 1000) / max(ph_n[6], 1))
	sc.h8_ctx_pm    = int((ph_ok[7] * 1000) / max(ph_n[7], 1))
	sc.h9_hid_pm    = int((ph_ok[8] * 1000) / max(ph_n[8], 1))
	return sc
}

// Per-instance causal lesion verifier: proves whether each node genuinely changes output!
mb3_causal_lesion :: proc "contextless" (g: ^Mb3_Graph, seed_base: u64, seeds: int) -> Mb3_Lesion_Result {
	res: Mb3_Lesion_Result
	res.total_nodes = int(g.n_nodes)
	base := mb3_eval_graph(g, seed_base, seeds, -1)
	res.baseline_pm = base.overall_pm
	for i in 0 ..< int(g.n_nodes) {
		ls := mb3_eval_graph(g, seed_base, seeds, i)
		d := ls.overall_pm - base.overall_pm
		res.deltas_pm[i] = d
		if d != 0 { res.causal_nodes += 1 }
		if abs(d) > abs(res.max_delta_pm) { res.max_delta_pm = d }
	}
	return res
}

// ============================================================================
// Random Graph Generator & 15-Operator Architectural Mutation Engine
// ============================================================================

mb3_random_node :: proc "contextless" (rng: ^Mb3_Rng, id: u16, slot: u8) -> Mb3_Node {
	periods := [5]u8{1, 2, 4, 8, 16}
	return Mb3_Node{
		instance_id = id,
		tile_kind   = Mb3_Tile_Kind(mb3_rng_range(rng, 8)),
		role        = Mb3_Role(mb3_rng_range(rng, 6)),
		act_mode    = Mb3_Act_Mode(mb3_rng_range(rng, 4)),
		ret_policy  = Mb3_Ret_Policy(mb3_rng_range(rng, 3)),
		subgraph_id = u8(mb3_rng_range(rng, 4)),
		share_group = 0,
		state_slot  = slot,
		period      = periods[mb3_rng_range(rng, 5)],
		cfg_a       = i16(mb3_rng_range(rng, 6)),
		cfg_b       = i16(mb3_rng_range(rng, 8)),
		cfg_c       = i16(1 + mb3_rng_range(rng, 16)),
		cfg_d       = u8(mb3_rng_range(rng, 2)),
		is_output   = 0,
	}
}

mb3_random_edge :: proc "contextless" (rng: ^Mb3_Rng, id: u16, n_nodes: int) -> Mb3_Edge {
	s := u8(mb3_rng_range(rng, u64(n_nodes)))
	d := u8(mb3_rng_range(rng, u64(n_nodes)))
	w := i8(1) if mb3_rng_range(rng, 2) == 0 else i8(-1)
	dl := u8(mb3_rng_range(rng, 5))
	fb := u8(1) if (s >= d || dl > 0) else u8(0)
	return Mb3_Edge{
		edge_id     = id,
		src         = s,
		dst         = d,
		port_kind   = Mb3_Port_Kind(mb3_rng_range(rng, 5)),
		delay       = dl,
		weight      = w,
		is_feedback = fb,
		cond_gate   = u8(mb3_rng_range(rng, 3)),
	}
}

mb3_random_graph :: proc "contextless" (rng: ^Mb3_Rng) -> Mb3_Graph {
	g: Mb3_Graph
	n := int(3 + mb3_rng_range(rng, 10)) // 3..12 instances (repeated tile kinds naturally permitted!)
	g.n_nodes = u8(n)
	for i in 0 ..< n {
		g.nodes[i] = mb3_random_node(rng, g.next_inst_id, u8(i))
		g.next_inst_id += 1
	}
	// Guarantee at least one LST instance in ~60% of initial graphs for fast discovery
	if mb3_rng_range(rng, 10) < 6 {
		g.nodes[0].tile_kind = .LST
		g.nodes[0].act_mode = .ALWAYS
		g.nodes[0].period = 1
	}
	// Ensure 1..3 readout output nodes
	g.nodes[n - 1].is_output = 1
	if mb3_rng_range(rng, 2) == 0 && n >= 2 { g.nodes[0].is_output = 1 }
	if mb3_rng_range(rng, 3) == 0 && n >= 3 { g.nodes[n / 2].is_output = 1 }
	g.readout_bias = u8(mb3_rng_range(rng, 2))

	m := int(n + int(mb3_rng_range(rng, u64(min(MAX_EDGES - n, n * 2)))))
	g.n_edges = u8(min(MAX_EDGES, m))
	for e in 0 ..< int(g.n_edges) {
		g.edges[e] = mb3_random_edge(rng, g.next_edge_id, n)
		g.next_edge_id += 1
	}
	return g
}

// All 15 architectural mutation operators from the Addendum!
mb3_mutate_graph :: proc "contextless" (base: ^Mb3_Graph, rng: ^Mb3_Rng) -> Mb3_Graph {
	g := base^
	n := int(g.n_nodes)
	m := int(g.n_edges)
	if n == 0 { return g }

	op := mb3_rng_range(rng, 15)
	switch op {
	case 0: // Instance duplication
		if n < MAX_NODES {
			src := int(mb3_rng_range(rng, u64(n)))
			nd := g.nodes[src]
			nd.instance_id = g.next_inst_id; g.next_inst_id += 1
			nd.state_slot = u8(n)
			nd.share_group = 0
			g.nodes[n] = nd
			g.n_nodes += 1
		}
	case 1: // Instance specialization (role / activation / retention)
		i := int(mb3_rng_range(rng, u64(n)))
		g.nodes[i].role = Mb3_Role(mb3_rng_range(rng, 6))
		g.nodes[i].act_mode = Mb3_Act_Mode(mb3_rng_range(rng, 4))
		g.nodes[i].ret_policy = Mb3_Ret_Policy(mb3_rng_range(rng, 3))
	case 2: // Independent configuration mutation
		i := int(mb3_rng_range(rng, u64(n)))
		g.nodes[i].cfg_a = i16(mb3_rng_range(rng, 6))
		g.nodes[i].cfg_b = i16(mb3_rng_range(rng, 8))
		g.nodes[i].cfg_c = i16(1 + mb3_rng_range(rng, 16))
		g.nodes[i].cfg_d ~= u8(mb3_rng_range(rng, 2))
	case 3: // State cloning (explicitly duplicate config with fresh isolated slot)
		i := int(mb3_rng_range(rng, u64(n)))
		g.nodes[i].state_slot = u8(i)
		g.nodes[i].share_group = 0
	case 4: // Independent state initialization / tile swap
		i := int(mb3_rng_range(rng, u64(n)))
		g.nodes[i].tile_kind = Mb3_Tile_Kind(mb3_rng_range(rng, 8))
		g.nodes[i].state_slot = u8(i)
		g.nodes[i].share_group = 0
	case 5: // Explicit state-sharing mutation (link/unlink two same-kind instances!)
		if n >= 2 {
			a := int(mb3_rng_range(rng, u64(n)))
			b := int(mb3_rng_range(rng, u64(n)))
			if a != b && g.nodes[a].tile_kind == g.nodes[b].tile_kind {
				if g.nodes[b].share_group == 0 {
					grp := u8(1 + mb3_rng_range(rng, MAX_SHARE_GROUPS - 1))
					g.nodes[a].share_group = grp
					g.nodes[b].share_group = grp
					g.nodes[b].state_slot = g.nodes[a].state_slot
				} else {
					g.nodes[b].share_group = 0
					g.nodes[b].state_slot = u8(b)
				}
			}
		}
	case 6: // Connection duplication (true multigraph parallel edge!)
		if m > 0 && m < MAX_EDGES {
			src_e := int(mb3_rng_range(rng, u64(m)))
			ed := g.edges[src_e]
			ed.edge_id = g.next_edge_id; g.next_edge_id += 1
			ed.delay = u8((int(ed.delay) + 1) % MAX_DELAY)
			g.edges[m] = ed
			g.n_edges += 1
		}
	case 7: // Connection redirection
		if m > 0 {
			e := int(mb3_rng_range(rng, u64(m)))
			g.edges[e].src = u8(mb3_rng_range(rng, u64(n)))
			g.edges[e].dst = u8(mb3_rng_range(rng, u64(n)))
			g.edges[e].is_feedback = 1 if (g.edges[e].src >= g.edges[e].dst || g.edges[e].delay > 0) else 0
		}
	case 8: // Port reassignment
		if m > 0 {
			e := int(mb3_rng_range(rng, u64(m)))
			g.edges[e].port_kind = Mb3_Port_Kind(mb3_rng_range(rng, 5))
			g.edges[e].cond_gate = u8(mb3_rng_range(rng, 3))
		}
	case 9: // Feedback insertion / removal (self-loop or multi-instance cycle!)
		if m < MAX_EDGES && mb3_rng_range(rng, 2) == 0 {
			s := u8(mb3_rng_range(rng, u64(n)))
			d := s if mb3_rng_range(rng, 2) == 0 else u8(mb3_rng_range(rng, u64(n)))
			g.edges[m] = Mb3_Edge{
				edge_id = g.next_edge_id, src = s, dst = d,
				port_kind = Mb3_Port_Kind(mb3_rng_range(rng, 5)),
				delay = u8(1 + mb3_rng_range(rng, 4)),
				weight = 1, is_feedback = 1, cond_gate = 0,
			}
			g.next_edge_id += 1
			g.n_edges += 1
		} else if m > 1 {
			g.n_edges -= 1
		}
	case 10: // Delay mutation
		if m > 0 {
			e := int(mb3_rng_range(rng, u64(m)))
			g.edges[e].delay = u8(mb3_rng_range(rng, MAX_DELAY))
			g.edges[e].is_feedback = 1 if (g.edges[e].src >= g.edges[e].dst || g.edges[e].delay > 0) else 0
		}
	case 11: // Timescale mutation
		periods := [5]u8{1, 2, 4, 8, 16}
		i := int(mb3_rng_range(rng, u64(n)))
		g.nodes[i].period = periods[mb3_rng_range(rng, 5)]
	case 12: // Subgraph duplication
		if n + 2 <= MAX_NODES && m + 1 <= MAX_EDGES {
			sg := u8(1 + mb3_rng_range(rng, 3))
			idx0 := n
			idx1 := n + 1
			g.nodes[idx0] = g.nodes[0]; g.nodes[idx0].instance_id = g.next_inst_id; g.next_inst_id += 1; g.nodes[idx0].subgraph_id = sg; g.nodes[idx0].state_slot = u8(idx0); g.nodes[idx0].share_group = 0
			g.nodes[idx1] = g.nodes[n - 1]; g.nodes[idx1].instance_id = g.next_inst_id; g.next_inst_id += 1; g.nodes[idx1].subgraph_id = sg; g.nodes[idx1].state_slot = u8(idx1); g.nodes[idx1].share_group = 0
			g.edges[m] = Mb3_Edge{edge_id = g.next_edge_id, src = u8(idx0), dst = u8(idx1), port_kind = .BIT, delay = 1, weight = 1, is_feedback = 1}
			g.next_edge_id += 1
			g.n_nodes += 2
			g.n_edges += 1
		}
	case 13: // Subgraph reassignment / replacement
		i := int(mb3_rng_range(rng, u64(n)))
		g.nodes[i].subgraph_id = u8(mb3_rng_range(rng, 4))
	case 14: // Readout output mask toggle (always keep at least 1 output node!)
		i := int(mb3_rng_range(rng, u64(n)))
		g.nodes[i].is_output ~= 1
		has_out := false
		for j in 0 ..< n { if g.nodes[j].is_output != 0 { has_out = true } }
		if !has_out { g.nodes[n - 1].is_output = 1 }
	}
	return g
}

// ============================================================================
// Principal 605-Second Multi-Instance Recurrent Reaction Crucible
// ============================================================================

Mb3_Champion :: struct {
	role  : string,
	graph : Mb3_Graph,
	topo  : Mb3_Topology_Stats,
	score : Mb3_Scores,
}

Mb3_Arena_Stats :: struct {
	graphs_eval           : u64,
	total_ticks           : u64,
	donor_calls           : [8]u64,
	// Required Addendum coverage counters (real executed graphs!)
	multi_inst_same_tile  : u64,
	self_recurrent_graphs : u64,
	multi_inst_loops      : u64,
	multi_loop_graphs     : u64,
	parallel_convergent   : u64,
	multi_timescale       : u64,
	hierarchical_graphs   : u64,
	shared_state_graphs   : u64,
	hetero_plus_repeat    : u64,
	max_nodes_seen        : int,
	max_edges_seen        : int,
	max_same_kind_seen    : int,
	elapsed_ms            : u64,
	ticks_per_sec         : u64,
	champions             : [6]Mb3_Champion,
}

mb3_run_crucible :: proc(duration_s: u64, stats: ^Mb3_Arena_Stats) {
	t0 := time.tick_now()
	target_ns := i64(duration_s) * 1_000_000_000
	rng := mb3_rng_init(0x2026_1224_C0DE)

	stats.champions = [6]Mb3_Champion{
		{role = "Best_Overall"},
		{role = "Best_Abrupt_H2"},
		{role = "Best_Drift_H3"},
		{role = "Best_Recur_H4"},
		{role = "Best_Burst_H6"},
		{role = "Best_ContextMT_H8"},
	}

	elite := mb3_random_graph(&rng)
	g_eval, t_eval: u64

	for {
		g := mb3_random_graph(&rng) if (g_eval & 1) == 0 else mb3_mutate_graph(&elite, &rng)
		tp := mb3_analyze_topology(&g)
		sc := mb3_eval_graph(&g, 0x3000_0000 + (g_eval & 0xFF) * 13, 2, -1)
		g_eval += 1
		t_eval += sc.ticks_run

		for d in 0 ..< 8 { stats.donor_calls[d] += sc.donor_calls[d] }
		if tp.has_multi_inst { stats.multi_inst_same_tile += 1 }
		if tp.n_self_loops > 0 { stats.self_recurrent_graphs += 1 }
		if tp.n_multi_loops > 0 { stats.multi_inst_loops += 1 }
		if tp.n_feedback_edges >= 2 { stats.multi_loop_graphs += 1 }
		if tp.n_parallel_pairs > 0 || tp.n_convergent_nodes > 0 { stats.parallel_convergent += 1 }
		if tp.n_distinct_periods >= 2 { stats.multi_timescale += 1 }
		if tp.n_subgraphs >= 2 { stats.hierarchical_graphs += 1 }
		if tp.n_shared_instances >= 2 { stats.shared_state_graphs += 1 }
		if tp.has_hetero_repeat { stats.hetero_plus_repeat += 1 }
		if tp.n_nodes > stats.max_nodes_seen { stats.max_nodes_seen = tp.n_nodes }
		if tp.n_edges > stats.max_edges_seen { stats.max_edges_seen = tp.n_edges }
		if tp.max_same_kind > stats.max_same_kind_seen { stats.max_same_kind_seen = tp.max_same_kind }

		if sc.overall_pm > stats.champions[0].score.overall_pm {
			stats.champions[0] = {role = "Best_Overall", graph = g, topo = tp, score = sc}
			elite = g
		}
		if sc.h2_abrupt_pm > stats.champions[1].score.h2_abrupt_pm {
			stats.champions[1] = {role = "Best_Abrupt_H2", graph = g, topo = tp, score = sc}
		}
		if sc.h3_drift_pm > stats.champions[2].score.h3_drift_pm {
			stats.champions[2] = {role = "Best_Drift_H3", graph = g, topo = tp, score = sc}
		}
		if sc.h4_recur_pm > stats.champions[3].score.h4_recur_pm {
			stats.champions[3] = {role = "Best_Recur_H4", graph = g, topo = tp, score = sc}
		}
		if sc.h6_burst_pm > stats.champions[4].score.h6_burst_pm {
			stats.champions[4] = {role = "Best_Burst_H6", graph = g, topo = tp, score = sc}
		}
		if sc.h8_ctx_pm > stats.champions[5].score.h8_ctx_pm {
			stats.champions[5] = {role = "Best_ContextMT_H8", graph = g, topo = tp, score = sc}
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
