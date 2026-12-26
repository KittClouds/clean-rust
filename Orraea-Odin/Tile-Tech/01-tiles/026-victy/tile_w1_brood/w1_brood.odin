package victy_w1_brood

// Tile Omega-1 · Broodmother Regulatory (ZERO sibling imports — imports ONLY victy_bus!)

import bus "../victy_bus"

Reg_Edge_4 :: struct #align(4) {
	knob_idx: u8,
	sig_idx:  u8,
	coeff:    i8,
	op_kind:  u8,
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

w1_init :: proc "contextless" (base_bias: u32, lineage_digest: u64) -> W1_Brood_State {
	return W1_Brood_State{
		genome = Genome_State_64{
			bias_packed = base_bias, active_knobs = 8, edge_count = 0, flags = 2, lineage_digest = lineage_digest,
		},
	}
}

w1_propose :: proc "contextless" (st: ^W1_Brood_State, frame: ^bus.Omega_Seam_Frame_64, base_bias: u32) -> (prop: bus.Omega_Tile_Proposal_64) {
	prop.src_tile_id = u8(bus.Victy_Tile_Id.W1_Brood)
	prop.warp_gen = frame.warp_gen
	st.genome.bias_packed = base_bias
	st.live_signals = {u8(frame.signal_word & 0xFF), u8((frame.signal_word >> 8) & 0xFF), u8((frame.signal_word >> 16) & 0xFF), u8((frame.signal_word >> 24) & 0xFF)}
	prop.bias_packed = base_bias
	prop.flags = bus.VICTY_PROP_HAS_BIAS
	prop.cost_billed = 0
	return prop
}
