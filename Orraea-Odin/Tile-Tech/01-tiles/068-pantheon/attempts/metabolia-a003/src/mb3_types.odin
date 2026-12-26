package pantheon_metabolia_a003

// ============================================================================
// PANTHEON-METABOLIA-a003 (POLYGENESIS ADDENDUM)
// Multi-Instance, Recurrent & Hierarchical Typed Directed Multigraph Runtime.
// Zero floats, zero `do`, zero discarded donor outputs, zero ground-truth
// preload. Every tile instance has independent identity, config, role,
// timescale, activation, retention, subgraph_id, and state_slot (with
// explicit state-sharing contracts).
// ============================================================================

MAX_NODES        :: 16
MAX_EDGES        :: 32
MAX_DELAY        :: 8
MAX_SHARE_GROUPS :: 4

Mb3_Rng :: struct { state: u64 }

mb3_rng_init :: #force_inline proc "contextless" (seed: u64) -> Mb3_Rng {
	return Mb3_Rng{state = seed ~ 0x9E37_79B9_7F4A_7C15}
}

mb3_rng_u64 :: #force_inline proc "contextless" (r: ^Mb3_Rng) -> u64 {
	r.state += 0x9E37_79B9_7F4A_7C15
	z := r.state
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

mb3_rng_range :: #force_inline proc "contextless" (r: ^Mb3_Rng, limit: u64) -> u64 {
	if limit <= 1 { return 0 }
	return mb3_rng_u64(r) % limit
}

mb3_mix64 :: #force_inline proc "contextless" (h, v: u64) -> u64 {
	return (h ~ v) * 0x0000_0100_0000_01B3
}

Mb3_Tile_Kind :: enum u8 {
	LST  = 0, // LST-a003 liquid_transducer
	QST2 = 1, // QST-V2 exact Walsh parity tracker
	CHR  = 2, // CHRONOCYTE Brent-Kung parallel prefix adder
	HM   = 3, // HOMEOSTASIS 0-ROM exact integer rsqrt regulator
	CRD  = 4, // CREDIT zero-float RMSNorm unit scaler
	HOLO = 5, // HOLO GF(2) bipolar binding & rotation
	PAL  = 6, // PALINDROMIA reversible CA transform
	WV   = 7, // WALSHVEIL exact FWHT spectrum
}

Mb3_Role :: enum u8 {
	FAST_ADAPT  = 0,
	PERSISTENT  = 1,
	REGULATOR   = 2,
	VERIFIER    = 3,
	ROUTER      = 4,
	SYNTHESIZER = 5,
}

Mb3_Act_Mode :: enum u8 {
	ALWAYS   = 0,
	ON_ERR   = 1,
	PERIODIC = 2,
	GATED    = 3,
}

Mb3_Ret_Policy :: enum u8 {
	RESET_ON_MELT = 0,
	PRESERVE      = 1,
	DECAY         = 2,
}

Mb3_Port_Kind :: enum u8 {
	BIT  = 0, // 1-bit signal (0/1)
	WORD = 1, // 64-bit LUT / code / bound word
	MAG  = 2, // signed i32 magnitude / spectrum / energy
	GAIN = 3, // integer gain / step modifier (1..6)
	GATE = 4, // binary gate / skip / mismatch control (0/1)
}

// Per-instance output/input port bundle (typed signals!)
Mb3_Ports :: struct {
	bit  : u8,
	word : u64,
	mag  : i32,
	gain : i16,
	gate : u8,
}

// One independently placed tile instance in the typed directed multigraph
Mb3_Node :: struct {
	instance_id : u16,          // Stable unique identity (independent of tile kind!)
	tile_kind   : Mb3_Tile_Kind,
	role        : Mb3_Role,
	act_mode    : Mb3_Act_Mode,
	ret_policy  : Mb3_Ret_Policy,
	subgraph_id : u8,           // 0 = root, 1..3 = hierarchical subgraphs
	share_group : u8,           // 0 = private state, 1..3 = explicit shared contract
	state_slot  : u8,           // Index into runtime.slots[]
	period      : u8,           // Timescale divider: 1, 2, 4, 8, 16
	// Independent per-tile integer configuration (up to 4 params)
	cfg_a       : i16,          // LST: plasticity (0..2) | QST2: fixed_need | CHR: shift_k | HM: shift_q | CRD: gain_scale | HOLO: rot_bits | PAL: rule_mode | WV: band_lo
	cfg_b       : i16,          // LST: addr_shift | QST2: eager (0/1) | CHR: bias | HM: gain_base | CRD: bias_q | HOLO: ctx_mode | PAL: horizon | WV: band_hi
	cfg_c       : i16,          // HM: damp_thresh | WV: thresh | LST: delay_fb | general threshold
	cfg_d       : u8,           // general flag (e.g. invert_bit / readout_weight)
	is_output   : u8,           // 1 if this node votes in the pre-observation prediction readout
}

// One typed directed edge in the multigraph (parallel edges allowed!)
Mb3_Edge :: struct {
	edge_id     : u16,
	src         : u8,           // Source node index (0..n_nodes-1), or 0xFF = external stream input
	dst         : u8,           // Destination node index (0..n_nodes-1)
	port_kind   : Mb3_Port_Kind,
	delay       : u8,           // 0 = same-tick propagation, 1..7 = explicit delay buffer ticks
	weight      : i8,           // Signed routing weight (-2..2, never 0 for active edge)
	is_feedback : u8,           // 1 if explicit feedback/recurrent edge (src >= dst or delayed)
	cond_gate   : u8,           // 0 = unconditional, 1 = deliver only if src.gate == 1, 2 = only if src.gate == 0
}

// Complete Reaction Network Genome (typed directed multigraph)
Mb3_Graph :: struct {
	n_nodes      : u8,
	n_edges      : u8,
	next_inst_id : u16,
	next_edge_id : u16,
	nodes        : [MAX_NODES]Mb3_Node,
	edges        : [MAX_EDGES]Mb3_Edge,
	readout_bias : u8, // Tie-break bias when output votes tie (0 or 1)
}

// Structural & diversity telemetry (tile-type diversity tracked SEPARATELY from instance diversity!)
Mb3_Topology_Stats :: struct {
	n_nodes            : int,
	n_edges            : int,
	unique_tile_kinds  : int,
	max_same_kind      : int,
	unique_configs     : int,
	n_subgraphs        : int,
	n_distinct_periods : int,
	n_self_loops       : int,
	n_multi_loops      : int,
	n_parallel_pairs   : int,
	n_convergent_nodes : int,
	n_shared_instances : int,
	n_feedback_edges   : int,
	has_multi_inst     : bool,
	has_hetero_repeat  : bool,
}

// Per-habitat & total execution scores + recurrence dynamics
Mb3_Scores :: struct {
	overall_pm        : int,
	h0_virgin_pm      : int,
	h1_stable_pm      : int,
	h2_abrupt_pm      : int,
	h3_drift_pm       : int,
	h4_recur_pm       : int,
	h5_indep_pm       : int,
	h6_burst_pm       : int,
	h8_ctx_pm         : int,
	h9_hid_pm         : int,
	// Execution & donor call accounting (real executed calls whose outputs are consumed!)
	donor_calls       : [8]u64,
	ticks_run         : u64,
	edges_delivered   : u64,
	delayed_delivered : u64,
	gated_skipped     : u64,
	// Recurrence dynamics
	state_changes     : u64,
	oscillations      : u64,
	convergences      : u64,
	divergences       : u64,
	// Active readout switches
	readout_flips     : u64,
}

Mb3_Lesion_Result :: struct {
	baseline_pm  : int,
	causal_nodes : int,
	total_nodes  : int,
	max_delta_pm : int,
	deltas_pm    : [MAX_NODES]int,
}
