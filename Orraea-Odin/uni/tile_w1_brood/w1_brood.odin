package uni_w1_brood

// Tile Omega-1 · Broodmother Regulatory (ZERO sibling tile imports — imports ONLY uni_bus!)
// Owns Genome_State_64 (64 B), Reg_Edge_4[12] (ADD + SAT_OR_MAX), interaction_bits[16].

import bus "../uni_bus"

Reg_Edge_4 :: struct #align(4) {
	knob_idx: u8,
	sig_idx:  u8,
	coeff:    i8,
	op_kind:  u8, // 0=ADD, 1=SAT_OR_MAX
}
#assert(size_of(Reg_Edge_4) == 4 && align_of(Reg_Edge_4) == 4)

Genome_State_64 :: struct #align(64) {
	bias_packed:    u32,
	active_knobs:   u8,
	edge_count:     u8,
	flags:          u16,
	edges:          [12]Reg_Edge_4,
	lineage_digest: u64,
}
#assert(size_of(Genome_State_64) == 64 && align_of(Genome_State_64) == 64)

W1_Brood_State :: struct #align(64) {
	genome:           Genome_State_64,
	interaction_bits: [16]u16,
	live_signals:     [4]u8,
	reg_tax_paid:     u64,
}
#assert(size_of(W1_Brood_State) <= 256)

w1_init :: proc "contextless" (base_bias: u32, lineage_digest: u64) -> W1_Brood_State {
	return W1_Brood_State{
		genome = Genome_State_64{
			bias_packed    = base_bias,
			active_knobs   = 8,
			edge_count     = 0, // Neutral by default for exact 1:1 Seeker equivalence!
			flags          = 1 << 1,
			lineage_digest = lineage_digest,
		},
	}
}

w1_clamp_stage :: #force_inline proc "contextless" (v: int) -> u8 {
	if v < 0 { return 0 }
	if v > 3 { return 3 }
	return u8(v)
}

w1_propose :: proc "contextless" (st: ^W1_Brood_State, frame: ^bus.Omega_Seam_Frame_64, base_bias: u32) -> (prop: bus.Omega_Tile_Proposal_64) {
	prop.src_tile_id = u8(bus.Uni_Tile_Id.W1_Brood)
	prop.warp_gen = frame.warp_gen
	// Sync bias from Childhood Capsule baseline (preserves inherited D_ESH/D_HSE genome!)
	st.genome.bias_packed = base_bias

	s0 := u8(frame.signal_word & 0xFF)         // contrad
	s1 := u8((frame.signal_word >> 8) & 0xFF)  // mem pressure
	s2 := u8((frame.signal_word >> 16) & 0xFF) // yield/stillness
	st.live_signals = {s0, s1, s2, u8((frame.signal_word >> 24) & 0xFF)}

	ec := int(st.genome.edge_count)
	if ec == 0 {
		prop.bias_packed = base_bias
		prop.flags = bus.UNI_PROP_HAS_BIAS
		prop.cost_billed = 0 // passive pass-through carries zero extra modulation tax
		return prop
	}
	if ec > 12 { ec = 12 }
	or_pos: [16]i32
	or_neg: [16]i32
	add_d:  [16]i32
	n := int(st.genome.active_knobs)
	if n > 16 { n = 16 }
	for ei in 0 ..< ec {
		e := st.genome.edges[ei]
		ki := int(e.knob_idx)
		si := int(e.sig_idx)
		if ki >= n || si >= 3 || e.coeff == 0 { continue }
		sv := i32(st.live_signals[si])
		if e.op_kind == 1 {
			if e.coeff > 0 { if sv > or_pos[ki] { or_pos[ki] = sv } }
			else           { if sv > or_neg[ki] { or_neg[ki] = sv } }
		} else {
			add_d[ki] += i32(e.coeff) * sv
		}
	}
	packed: u32 = 0
	for ki in 0 ..< n {
		base := i32((base_bias >> uint(2 * ki)) & 3)
		packed |= u32(w1_clamp_stage(int(base + add_d[ki] + or_pos[ki] - or_neg[ki]))) << uint(2 * ki)
	}
	st.reg_tax_paid += u64(ec)
	prop.bias_packed = packed
	prop.flags = bus.UNI_PROP_HAS_BIAS
	prop.cost_billed = u32(ec)
	return prop
}
