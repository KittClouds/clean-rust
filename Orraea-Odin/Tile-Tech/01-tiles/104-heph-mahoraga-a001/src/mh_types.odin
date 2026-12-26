package heph_mahoraga

// ============================================================================
// HEPH-MAHORAGA-A001 (Tile #104) · The Mahoraga Wheel Hephaestus Factorial
//
// Pure-integer Vulkan 1.3 + CPU bit-exact factorial crossing 5 architectural
// factors (4 x 4 x 4 x 3 x 2 = 384 distinct architectures) across 6 brutal
// Mahoraga habitats (H0..H5) = 2,304 cells x 4,096 episodes = 9,437,184
// episodes (~1.21 billion ticks).
//
// Zero floats, zero `do`, zero `/` or `%` in `src/*.odin`.
// ============================================================================

MH_WG_SIZE       :: u32(128)
MH_TICKS         :: u32(128)
MH_EPISODES_CELL :: u32(4096)

MH_NUM_A :: 4 // Core Acquirer
MH_NUM_B :: 4 // Temporal / Counterfactual Engine
MH_NUM_C :: 4 // Reflex / Ambush / Contextual Shield
MH_NUM_D :: 3 // Memory Geometry / Crossover
MH_NUM_E :: 2 // Observation Noise Regime
MH_NUM_H :: 6 // Habitats

MH_NUM_ARCHS :: MH_NUM_A * MH_NUM_B * MH_NUM_C * MH_NUM_D * MH_NUM_E // 384
MH_NUM_CELLS :: MH_NUM_ARCHS * MH_NUM_H                              // 2,304

A_Core :: enum u32 {
	A0_STATIC_COPY    = 0,
	A1_PORTFOLIO_CW15 = 1,
	A2_NEMESIS_WHEEL  = 2,
	A3_CW_PLUS_NEMESIS = 3,
}

B_Temporal :: enum u32 {
	B0_FORWARD_ONLY      = 0,
	B1_JANUS_REWIND_MITM = 1,
	B2_CHRONO_SPLICE     = 2,
	B3_MULTI_TIMELINE_4X = 3,
}

C_Shield :: enum u32 {
	C0_NO_SHIELD        = 0,
	C1_JESTER_ECHO_V2   = 1,
	C2_LIQUITSUGI_VISC  = 2,
	C3_QUANTUM_MIND_CTX = 3,
}

D_Memory :: enum u32 {
	D0_SINGLE_REG     = 0,
	D1_SLOT4_BANK     = 1,
	D2_MORPHOGEN_CROSS = 2,
}

E_Noise :: enum u32 {
	E0_CLEAN_OBS   = 0,
	E1_NOISY_20PCT = 1,
}

H_Habitat :: enum u32 {
	H0_FAST_SWITCH_SEQ      = 0,
	H1_AMBUSH_STORM         = 1,
	H2_COUNTERFACTUAL_RETRO = 2,
	H3_CONTEXTUAL_PARADOX   = 3,
	H4_COMPOUND_ESCALATION  = 4,
	H5_PURE_NOISE_TRAP      = 5,
}

// 32-byte GPU/CPU task descriptor (matches GLSL std430 TaskSpec exactly)
Mh_Task_32 :: struct {
	a_core:   u32,
	b_temp:   u32,
	c_shield: u32,
	d_mem:    u32,
	e_noise:  u32,
	habitat:  u32,
	seed:     u32,
	ticks:    u32,
}

// 32-byte GPU/CPU result descriptor (matches GLSL std430 CellResult exactly)
Mh_Result_32 :: struct {
	correct_all:      u32, // exact matches against uncorrupted y_true across all 128 ticks
	correct_post:     u32, // exact matches in second half (t >= 64, post-escalation/post-shift)
	switches:         u32, // total law switches / adaptation events (measures thrash on H5!)
	ambush_survived:  u32, // ticks where shock/ambush did not corrupt active law
	work_ops:         u32, // exact billed integer evaluation & search ops
	ctx_splits:       u32, // contextual or multi-timeline split activations
	cross_hits:       u32, // morphogen crossover / nemesis synthesis activations
	state_digest:     u32, // deterministic final state digest for bit-exact parity
}

#assert(size_of(Mh_Task_32) == 32)
#assert(size_of(Mh_Result_32) == 32)

mh_a_name :: proc(v: u32) -> string {
	switch v {
	case 0: return "A0_STATIC_COPY"
	case 1: return "A1_PORTFOLIO_CW15"
	case 2: return "A2_NEMESIS_WHEEL"
	case 3: return "A3_CW_PLUS_NEMESIS"
	}
	return "A_UNK"
}

mh_b_name :: proc(v: u32) -> string {
	switch v {
	case 0: return "B0_FORWARD_ONLY"
	case 1: return "B1_JANUS_REWIND_MITM"
	case 2: return "B2_CHRONO_SPLICE"
	case 3: return "B3_MULTI_TIMELINE_4X"
	}
	return "B_UNK"
}

mh_c_name :: proc(v: u32) -> string {
	switch v {
	case 0: return "C0_NO_SHIELD"
	case 1: return "C1_JESTER_ECHO_V2"
	case 2: return "C2_LIQUITSUGI_VISC"
	case 3: return "C3_QUANTUM_MIND_CTX"
	}
	return "C_UNK"
}

mh_d_name :: proc(v: u32) -> string {
	switch v {
	case 0: return "D0_SINGLE_REG"
	case 1: return "D1_SLOT4_BANK"
	case 2: return "D2_MORPHOGEN_CROSS"
	}
	return "D_UNK"
}

mh_e_name :: proc(v: u32) -> string {
	return "E0_CLEAN_OBS" if v == 0 else "E1_NOISY_20PCT"
}

mh_h_name :: proc(v: u32) -> string {
	switch v {
	case 0: return "H0_FAST_SWITCH_SEQ"
	case 1: return "H1_AMBUSH_STORM"
	case 2: return "H2_COUNTERFACTUAL_RETRO"
	case 3: return "H3_CONTEXTUAL_PARADOX"
	case 4: return "H4_COMPOUND_ESCALATION"
	case 5: return "H5_PURE_NOISE_TRAP"
	}
	return "H_UNK"
}
