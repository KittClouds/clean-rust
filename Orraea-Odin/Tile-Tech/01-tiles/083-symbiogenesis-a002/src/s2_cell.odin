package symbiogenesis_a002

// ============================================================================
// SYMBIOGENESIS-a002 · Cayley-Ported Cellular Engine & Exact Histogram-LUT4
// Zero floats, zero gradients, zero `do`, zero `/` or `%`.
// ============================================================================

s2_eval_lut4 :: #force_inline proc "contextless" (lut: u16, idx: u32) -> u64 {
	return u64((lut >> (idx & 0xF)) & 1)
}

s2_pick_wire :: #force_inline proc "contextless" (wires: u16, sel: u32) -> u32 {
	return u32((wires >> (sel & 0xF)) & 1)
}

s2_read_port :: #force_inline proc "contextless" (
	t: ^S2_Tissue,
	g: ^S2_Graph,
	i: int,
	port_id: u8,
	src_s0, src_s1: u64,
) -> (v0, v1: u64) {
	if port_id == 0xFF || int(port_id) >= t.n { return 0, 0 }
	p := int(port_id)
	// Respect adaptive edge pruning mask!
	if (t.edge_mask[i] & (u64(1) << u64(p))) == 0 { return 0, 0 }
	src_idx := u64(g.shuf[p]) if t.shuffled else u64(p)
	v0 = (src_s0 >> src_idx) & 1
	v1 = (src_s1 >> src_idx) & 1
	return
}

s2_build_cell_wires :: proc "contextless" (
	t: ^S2_Tissue,
	g: ^S2_Graph,
	i: int,
	x0, x1: u64,
	src_s0, src_s1: u64,
	cnt: ^S2_Counters,
) -> u16 {
	my_s0 := (t.s0 >> u64(i)) & 1
	my_s1 := (t.s1 >> u64(i)) & 1

	pl0, pl1: u64 = 0, 0
	pr0, pr1: u64 = 0, 0
	p20: u64 = 0
	p30: u64 = 0
	mxor0, mor0, mmaj0, mand0: u64 = 0, 0, 0, 0

	if !t.no_comm {
		mask := t.edge_mask[i]
		if mask != 0 {
			deg := s2_popcount64(mask)
			cnt.msg_bits += u64(deg) << 1
			cnt.prim_ops += u64(deg) << 1

			pl0, pl1 = s2_read_port(t, g, i, g.port_l[i], src_s0, src_s1)
			pr0, pr1 = s2_read_port(t, g, i, g.port_r[i], src_s0, src_s1)
			p20, _ = s2_read_port(t, g, i, g.port_2[i], src_s0, src_s1)
			p30, _ = s2_read_port(t, g, i, g.port_3[i], src_s0, src_s1)

			// Compute pooled neighbor aggregates respecting shuffled ablation.
			eff0 := src_s0
			if t.shuffled {
				ps0: u64 = 0
				tmp := mask
				for tmp != 0 {
					j := s2_ctz64(tmp)
					tmp &= tmp - 1
					ps0 |= ((src_s0 >> u64(g.shuf[j])) & 1) << u64(j)
				}
				eff0 = ps0
			}
			pop0 := s2_popcount64(eff0 & mask)
			mxor0 = u64(pop0 & 1)
			mor0  = 1 if pop0 > 0 else 0
			mmaj0 = 1 if (pop0 << 1) >= deg else 0
			mand0 = 1 if pop0 == deg else 0
		}
	}

	wires: u16 = 0
	wires |= u16(my_s0)  << 0
	wires |= u16(my_s1)  << 1
	wires |= u16(x0 & 1) << 2
	wires |= u16(x1 & 1) << 3
	wires |= u16(pl0)    << 4
	wires |= u16(pr0)    << 5
	wires |= u16(pl1)    << 6
	wires |= u16(pr1)    << 7
	wires |= u16(mxor0)  << 8
	wires |= u16(mor0)   << 9
	wires |= u16(mmaj0)  << 10
	wires |= u16(mand0)  << 11
	wires |= u16(p20)    << 12
	wires |= u16(p30)    << 13
	// bit 14 = const 0
	wires |= u16(1)      << 15 // bit 15 = const 1
	return wires
}

s2_eval_proc :: #force_inline proc "contextless" (p: ^S2_Proc_8, wires: u16) -> (ns0, ns1: u64, idx0: u32) {
	idx0 = s2_pick_wire(wires, u32(p.sel0 & 0xF)) |
		(s2_pick_wire(wires, u32((p.sel0 >> 4) & 0xF)) << 1) |
		(s2_pick_wire(wires, u32((p.sel0 >> 8) & 0xF)) << 2) |
		(s2_pick_wire(wires, u32((p.sel0 >> 12) & 0xF)) << 3)
	idx1 := s2_pick_wire(wires, u32(p.sel1 & 0xF)) |
		(s2_pick_wire(wires, u32((p.sel1 >> 4) & 0xF)) << 1) |
		(s2_pick_wire(wires, u32((p.sel1 >> 8) & 0xF)) << 2) |
		(s2_pick_wire(wires, u32((p.sel1 >> 12) & 0xF)) << 3)
	ns0 = s2_eval_lut4(p.lut0, idx0)
	ns1 = s2_eval_lut4(p.lut1, idx1)
	return
}

s2_step_tissue :: proc "contextless" (
	t: ^S2_Tissue,
	g: ^S2_Graph,
	in_x0, in_x1: u64,
	cnt: ^S2_Counters,
) -> (changed: bool) {
	old0 := t.s0
	old1 := t.s1
	msg0 := t.prev_s0 if t.delayed else old0
	msg1 := t.prev_s1 if t.delayed else old1

	if t.update_m == .SYNC {
		next0: u64 = 0
		next1: u64 = 0
		for i in 0..<t.n {
			p := &t.procs[0] if t.shared else &t.procs[i]
			wires := s2_build_cell_wires(t, g, i, (in_x0 >> u64(i)) & 1, (in_x1 >> u64(i)) & 1, msg0, msg1, cnt)
			ns0, ns1, _ := s2_eval_proc(p, wires)
			next0 |= ns0 << u64(i)
			next1 |= ns1 << u64(i)
			cnt.prim_ops += 10
		}
		t.prev_s0 = old0
		t.prev_s1 = old1
		t.s0 = next0
		t.s1 = next1
	} else {
		for k in 0..<t.n {
			i: int
			switch t.update_m {
			case .ASYNC_FWD:  i = k
			case .ASYNC_REV:  i = t.n - 1 - k
			case .ASYNC_SHUF: i = int(g.sweep[k])
			case .SYNC:       i = k
			}
			p := &t.procs[0] if t.shared else &t.procs[i]
			src0 := t.prev_s0 if t.delayed else t.s0
			src1 := t.prev_s1 if t.delayed else t.s1
			wires := s2_build_cell_wires(t, g, i, (in_x0 >> u64(i)) & 1, (in_x1 >> u64(i)) & 1, src0, src1, cnt)
			ns0, ns1, _ := s2_eval_proc(p, wires)
			bit := u64(1) << u64(i)
			t.s0 = (t.s0 & ~bit) | (ns0 << u64(i))
			t.s1 = (t.s1 & ~bit) | (ns1 << u64(i))
			cnt.prim_ops += 10
		}
		t.prev_s0 = old0
		t.prev_s1 = old1
	}
	cnt.passes_run += 1
	return (t.s0 != old0) || (t.s1 != old1)
}

s2_init_tissue :: proc "contextless" (t: ^S2_Tissue, g: ^S2_Graph, ctrl: S2_Control, seed: u64) {
	t^ = {}
	t.n = g.n
	rng := seed ~ 0x52A0_0001
	t.shared = (ctrl == .COMM_FIXED_SHARED || ctrl == .ADAPTIVE_PRUNE_G)
	t.no_comm = (ctrl == .MONOLITHIC || ctrl == .INDEPENDENT)
	t.shuffled = (ctrl == .SHUFFLED_COMM)
	t.delayed = (ctrl == .DELAYED_COMM)
	for i in 0..<g.n {
		t.edge_mask[i] = 0 if t.no_comm else g.adj[i]
	}
	n_procs := 1 if t.shared else g.n
	for p_i in 0..<n_procs {
		sel0 := u16(s2_sm64(&rng) & 0x3333) if t.no_comm else u16(s2_sm64(&rng) & 0xFFFF)
		sel1 := u16(s2_sm64(&rng) & 0x3333) if t.no_comm else u16(s2_sm64(&rng) & 0xFFFF)
		t.procs[p_i] = S2_Proc_8{
			lut0 = u16(s2_sm64(&rng) & 0xFFFF),
			lut1 = u16(s2_sm64(&rng) & 0xFFFF),
			sel0 = sel0,
			sel1 = sel1,
		}
	}
}

s2_law_bytes :: #force_inline proc "contextless" (t: ^S2_Tissue) -> u32 {
	if t.shared { return u32(size_of(S2_Proc_8)) }
	return u32(t.n * size_of(S2_Proc_8))
}

s2_state_bytes :: #force_inline proc "contextless" (n: int) -> (bits: u32, bytes: u32) {
	bits = u32(n * 2)
	bytes = (bits + 7) >> 3
	return
}

s2_count_edges :: proc "contextless" (t: ^S2_Tissue) -> u32 {
	s: u32 = 0
	for i in 0..<t.n { s += s2_popcount64(t.edge_mask[i]) }
	return s >> 1
}

s2_mutate_tissue :: proc "contextless" (t: ^S2_Tissue, rng: ^u64, big_step: bool) {
	n_procs := 1 if t.shared else t.n
	flips := 2 if big_step else 1
	for _ in 0..<flips {
		pi := s2_rand_lt(rng, n_procs)
		kind := s2_sm64(rng) & 3
		switch kind {
		case 0: t.procs[pi].lut0 ~= u16(1) << u16(s2_sm64(rng) & 15)
		case 1: t.procs[pi].lut1 ~= u16(1) << u16(s2_sm64(rng) & 15)
		case 2:
			nib := u16((s2_sm64(rng) & 3) << 2)
			nw := u16(s2_sm64(rng) & 3) if t.no_comm else u16(s2_sm64(rng) & 15)
			t.procs[pi].sel0 = (t.procs[pi].sel0 & ~(u16(0xF) << nib)) | (nw << nib)
		case 3:
			nib := u16((s2_sm64(rng) & 3) << 2)
			nw := u16(s2_sm64(rng) & 3) if t.no_comm else u16(s2_sm64(rng) & 15)
			t.procs[pi].sel1 = (t.procs[pi].sel1 & ~(u16(0xF) << nib)) | (nw << nib)
		}
	}
}
