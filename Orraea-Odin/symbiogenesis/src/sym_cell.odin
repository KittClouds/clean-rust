package symbiogenesis

// ============================================================================
// SYMBIOGENESIS-a001 · Pure Integer Cellular Execution Engine
// Zero floats, zero gradients, zero `do`, zero `/` or `%`.
// Every single message bit and primitive operation is explicitly billed!
// ============================================================================

sym_eval_lut4 :: #force_inline proc "contextless" (lut: u16, idx: u32) -> u64 {
	return u64((lut >> (idx & 0xF)) & 1)
}

sym_pick_wire :: #force_inline proc "contextless" (wires: u16, sel: u32) -> u32 {
	return u32((wires >> (sel & 0xF)) & 1)
}

// Compute the 16 input wires for cell i (bitmask packed in u16!) from local state,
// local input (x0, x1), and neighbor message states (src_s0, src_s1).
sym_build_cell_wires :: proc "contextless" (
	t: ^Sym_Tissue,
	g: ^Sym_Graph,
	i: int,
	x0, x1: u64,
	src_s0, src_s1: u64,
	cnt: ^Sym_Counters,
) -> u16 {
	my_s0 := (t.s0 >> u64(i)) & 1
	my_s1 := (t.s1 >> u64(i)) & 1

	msg_xor0: u64 = 0
	msg_or0:  u64 = 0
	msg_xor1: u64 = 0
	msg_maj0: u64 = 0
	msg_f0:   u64 = 0
	msg_f1:   u64 = 0
	msg_l0:   u64 = 0
	msg_l1:   u64 = 0
	msg_and0: u64 = 0
	msg_and1: u64 = 0

	if !t.no_comm {
		mask := t.edge_mask[i]
		if mask != 0 {
			eff0 := src_s0
			eff1 := src_s1
			if t.shuffled {
				// Permute incoming source states deterministically (breaks routing geometry!).
				ps0: u64 = 0
				ps1: u64 = 0
				tmp := mask
				for tmp != 0 {
					j := sym_ctz64(tmp)
					tmp &= tmp - 1
					pj := u64(g.shuf[j])
					ps0 |= ((src_s0 >> pj) & 1) << u64(j)
					ps1 |= ((src_s1 >> pj) & 1) << u64(j)
				}
				eff0 = ps0
				eff1 = ps1
			}
			deg := sym_popcount64(mask)
			// Bill exact transferred bits (2 bits per active edge read!) + aggregation ops!
			cnt.msg_bits += u64(deg) << 1
			cnt.prim_ops += u64(deg) << 1

			m0 := eff0 & mask
			m1 := eff1 & mask
			pop0 := sym_popcount64(m0)
			pop1 := sym_popcount64(m1)
			msg_xor0 = u64(pop0 & 1)
			msg_or0  = 1 if pop0 > 0 else 0
			msg_xor1 = u64(pop1 & 1)
			msg_maj0 = 1 if (pop0 << 1) >= deg else 0
			msg_and0 = 1 if pop0 == deg else 0
			msg_and1 = 1 if pop1 == deg else 0

			lo := sym_ctz64(mask)
			hi := sym_msb64(mask)
			msg_f0 = (eff0 >> u64(lo)) & 1
			msg_f1 = (eff1 >> u64(lo)) & 1
			msg_l0 = (eff0 >> u64(hi)) & 1
			msg_l1 = (eff1 >> u64(hi)) & 1
		}
	}

	wires: u16 = 0
	wires |= u16(my_s0)    << 0
	wires |= u16(my_s1)    << 1
	wires |= u16(x0 & 1)   << 2
	wires |= u16(x1 & 1)   << 3
	wires |= u16(msg_xor0) << 4
	wires |= u16(msg_or0)  << 5
	wires |= u16(msg_xor1) << 6
	wires |= u16(msg_maj0) << 7
	wires |= u16(msg_f0)   << 8
	wires |= u16(msg_f1)   << 9
	wires |= u16(msg_l0)   << 10
	wires |= u16(msg_l1)   << 11
	wires |= u16(msg_and0) << 12
	wires |= u16(msg_and1) << 13
	// bit 14 = const 0
	wires |= u16(1)        << 15 // bit 15 = const 1
	return wires
}

sym_eval_proc :: #force_inline proc "contextless" (p: ^Sym_Proc_8, wires: u16) -> (ns0, ns1: u64) {
	i0 := sym_pick_wire(wires, u32(p.sel0 & 0xF)) |
		(sym_pick_wire(wires, u32((p.sel0 >> 4) & 0xF)) << 1) |
		(sym_pick_wire(wires, u32((p.sel0 >> 8) & 0xF)) << 2) |
		(sym_pick_wire(wires, u32((p.sel0 >> 12) & 0xF)) << 3)
	i1 := sym_pick_wire(wires, u32(p.sel1 & 0xF)) |
		(sym_pick_wire(wires, u32((p.sel1 >> 4) & 0xF)) << 1) |
		(sym_pick_wire(wires, u32((p.sel1 >> 8) & 0xF)) << 2) |
		(sym_pick_wire(wires, u32((p.sel1 >> 12) & 0xF)) << 3)
	ns0 = sym_eval_lut4(p.lut0, i0)
	ns1 = sym_eval_lut4(p.lut1, i1)
	return
}

// Single cellular recurrence pass (SYNC double-buffered OR ASYNC in-place).
sym_step_tissue :: proc "contextless" (
	t: ^Sym_Tissue,
	g: ^Sym_Graph,
	in_x0, in_x1: u64,
	cnt: ^Sym_Counters,
) -> (changed: bool) {
	old0 := t.s0
	old1 := t.s1
	msg_src0 := t.prev_s0 if t.delayed else old0
	msg_src1 := t.prev_s1 if t.delayed else old1

	if t.update_m == .SYNC {
		next0: u64 = 0
		next1: u64 = 0
		for i in 0..<t.n {
			p := &t.procs[0] if t.shared else &t.procs[i]
			x0 := (in_x0 >> u64(i)) & 1
			x1 := (in_x1 >> u64(i)) & 1
			wires := sym_build_cell_wires(t, g, i, x0, x1, msg_src0, msg_src1, cnt)
			ns0, ns1 := sym_eval_proc(p, wires)
			next0 |= ns0 << u64(i)
			next1 |= ns1 << u64(i)
			cnt.prim_ops += 10 // 8 wire picks + 2 LUT lookups
		}
		t.prev_s0 = old0
		t.prev_s1 = old1
		t.s0 = next0
		t.s1 = next1
	} else {
		// ASYNC: in-place Gauss-Seidel update (cell i sees updated 0..i-1 immediately!).
		for i in 0..<t.n {
			p := &t.procs[0] if t.shared else &t.procs[i]
			x0 := (in_x0 >> u64(i)) & 1
			x1 := (in_x1 >> u64(i)) & 1
			src0 := t.prev_s0 if t.delayed else t.s0
			src1 := t.prev_s1 if t.delayed else t.s1
			wires := sym_build_cell_wires(t, g, i, x0, x1, src0, src1, cnt)
			ns0, ns1 := sym_eval_proc(p, wires)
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

sym_init_tissue :: proc "contextless" (t: ^Sym_Tissue, g: ^Sym_Graph, ctrl: Sym_Control, seed: u64) {
	t^ = {}
	t.n = g.n
	rng := seed ~ 0x51A0_0001
	t.shared = (ctrl == .COMM_FIXED_SHARED)
	t.no_comm = (ctrl == .MONOLITHIC || ctrl == .INDEPENDENT)
	t.shuffled = (ctrl == .SHUFFLED_COMM)
	t.delayed = (ctrl == .DELAYED_COMM)

	for i in 0..<g.n {
		t.edge_mask[i] = 0 if t.no_comm else g.adj[i]
	}

	// Random task-agnostic initial executable law (ZERO hardcoded algorithms!).
	n_procs := 1 if t.shared else g.n
	for p_i in 0..<n_procs {
		sel0 := u16(sym_sm64(&rng) & 0x3333) if t.no_comm else u16(sym_sm64(&rng) & 0xFFFF)
		sel1 := u16(sym_sm64(&rng) & 0x3333) if t.no_comm else u16(sym_sm64(&rng) & 0xFFFF)
		t.procs[p_i] = Sym_Proc_8{
			lut0 = u16(sym_sm64(&rng) & 0xFFFF),
			lut1 = u16(sym_sm64(&rng) & 0xFFFF),
			sel0 = sel0,
			sel1 = sel1,
		}
	}
}

sym_law_bytes :: #force_inline proc "contextless" (t: ^Sym_Tissue) -> u32 {
	if t.shared { return u32(size_of(Sym_Proc_8)) }
	return u32(t.n * size_of(Sym_Proc_8))
}

sym_state_bytes :: #force_inline proc "contextless" (n: int) -> (bits: u32, bytes: u32) {
	bits = u32(n * SYM_LANES)
	bytes = (bits + 7) >> 3
	return
}

// Local error-driven integer mutation of (theta, optionally edge_mask G).
// Pure zero-float, zero-gradient discrete perturbation!
sym_mutate_tissue :: proc "contextless" (t: ^Sym_Tissue, g: ^Sym_Graph, rng: ^u64, big_step: bool) {
	n_procs := 1 if t.shared else t.n
	flips := 2 if big_step else 1
	for _ in 0..<flips {
		// When adaptive communication is enabled, 25% chance to toggle an edge in G!
		if t.adaptive_g && !t.no_comm && (sym_sm64(rng) & 3) == 0 {
			u := sym_rand_lt(rng, t.n)
			v := sym_rand_lt(rng, t.n)
			if u != v {
				bit := u64(1) << u64(v)
				// Allow toggling any edge (true adaptive rewiring!) — tracked explicitly!
				t.edge_mask[u] ~= bit
				continue
			}
			_ = g
		}
		pi := sym_rand_lt(rng, n_procs)
		kind := sym_sm64(rng) & 3
		switch kind {
		case 0:
			t.procs[pi].lut0 ~= u16(1) << u16(sym_sm64(rng) & 15)
		case 1:
			t.procs[pi].lut1 ~= u16(1) << u16(sym_sm64(rng) & 15)
		case 2:
			nib := u16((sym_sm64(rng) & 3) << 2)
			nw := u16(sym_sm64(rng) & 3) if t.no_comm else u16(sym_sm64(rng) & 15)
			t.procs[pi].sel0 = (t.procs[pi].sel0 & ~(u16(0xF) << nib)) | (nw << nib)
		case 3:
			nib := u16((sym_sm64(rng) & 3) << 2)
			nw := u16(sym_sm64(rng) & 3) if t.no_comm else u16(sym_sm64(rng) & 15)
			t.procs[pi].sel1 = (t.procs[pi].sel1 & ~(u16(0xF) << nib)) | (nw << nib)
		}
	}
}
