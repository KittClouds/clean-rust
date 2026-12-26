package pantheon_metabolia_a004

// ============================================================================
// PANTHEON-METABOLIA-a004 (VIVARIUM) · Functional Reaction Networks
// 12 genuinely functional native donor types, explicit validated port
// contracts (absent != zero), two-phase read-only Query + Adaptation
// transaction, Tarjan SCC cycle analysis, executable subgraph boundaries,
// 14 habitats, causal verification ladder, and validated Cold-H continuation.
// Zero floats, zero `do`, zero local analogues, zero ground-truth preloads.
// ============================================================================

MAX_NODES        :: 16
MAX_EDGES        :: 32
MAX_DELAY        :: 8
MAX_SUBGRAPHS    :: 4
MAX_SHARE_GROUPS :: 4
NUM_DONORS       :: 12
NUM_HABITATS     :: 14

Mb4_Rng :: struct { state: u64 }

mb4_rng_init :: #force_inline proc "contextless" (seed: u64) -> Mb4_Rng {
	return Mb4_Rng{state = seed ~ 0x9E37_79B9_7F4A_7C15}
}

mb4_rng_u64 :: #force_inline proc "contextless" (r: ^Mb4_Rng) -> u64 {
	r.state += 0x9E37_79B9_7F4A_7C15
	z := r.state
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

mb4_rng_range :: #force_inline proc "contextless" (r: ^Mb4_Rng, limit: u64) -> u64 {
	if limit <= 1 { return 0 }
	return mb4_rng_u64(r) % limit
}

mb4_mix64 :: #force_inline proc "contextless" (h, v: u64) -> u64 {
	return (h ~ v) * 0x0000_0100_0000_01B3
}

// 12 live native donor types (zero local analogues!)
Mb4_Tile_Kind :: enum u8 {
	LST  = 0,  // liquid_transducer-a003 (adaptive law + shelter)
	QST3 = 1,  // qst-v3 (signed+turned Walsh parity, exact skip)
	QST2 = 2,  // qst/v2 (unsigned Walsh parity)
	SG2  = 3,  // synaptogenesis-a002 (physically sparse Gda2_Sparse_64)
	ACT  = 4,  // act (32 B hillclimbed SiLU/GELU PWL)
	XBAR = 5,  // crossbar (64-pt signed FWHT syndrome)
	CHR  = 6,  // chronocyte (Brent-Kung parallel prefix adder)
	HM   = 7,  // homeostasis (0-ROM exact integer rsqrt regulator)
	CRD  = 8,  // credit (zero-float RMSNorm unit scaler)
	HOLO = 9,  // holo (GF(2) bipolar binding & rotation)
	PAL  = 10, // palindromia (reversible CA transform)
	WV   = 11, // walshveil (exact FWHT spectrum)
}

Mb4_Role :: enum u8 {
	FAST_ADAPT  = 0,
	PERSISTENT  = 1,
	REGULATOR   = 2,
	VERIFIER    = 3,
	ROUTER      = 4,
	SYNTHESIZER = 5,
}

Mb4_Act_Mode :: enum u8 {
	ALWAYS   = 0,
	ON_ERR   = 1,
	PERIODIC = 2,
	GATED    = 3,
}

Mb4_Ret_Policy :: enum u8 {
	RESET_ON_MELT = 0,
	PRESERVE      = 1,
	DECAY         = 2,
}

Mb4_Port_Kind :: enum u8 {
	BIT  = 0, // 1-bit signal (0/1)
	WORD = 1, // 64-bit word (LUT / Walsh code / bound vector)
	MAG  = 2, // signed i32 magnitude / energy / score
	GAIN = 3, // integer learning gain modifier (1..6)
	GATE = 4, // binary gate / shield / skip control (0/1)
}

PORT_MASK_BIT  :: u8(1 << 0)
PORT_MASK_WORD :: u8(1 << 1)
PORT_MASK_MAG  :: u8(1 << 2)
PORT_MASK_GAIN :: u8(1 << 3)
PORT_MASK_GATE :: u8(1 << 4)

// Explicit typed port bundle distinguishing ABSENT signal (valid_mask bit == 0) from ZERO value!
Mb4_Port_Val :: struct {
	bit        : u8,
	word       : u64,
	mag        : i32,
	gain       : i16,
	gate       : u8,
	valid_mask : u8, // Bitmask of PORT_MASK_* actually present!
}

// Explicit per-instance configuration (independent of tile kind!)
Mb4_Node :: struct {
	instance_id : u16,
	tile_kind   : Mb4_Tile_Kind,
	role        : Mb4_Role,
	act_mode    : Mb4_Act_Mode,
	ret_policy  : Mb4_Ret_Policy,
	subgraph_id : u8,  // 0 = root, 1..3 = executable hierarchical subgraphs
	share_group : u8,  // 0 = private state, 1..3 = validated explicit sharing contract
	state_slot  : u8,  // Index into Mb4_Runtime.slots[]
	period      : u8,  // 1, 2, 4, 8, 16
	cfg_a       : i16, // tile-specific param A
	cfg_b       : i16, // tile-specific param B
	cfg_c       : i16, // tile-specific param C
	cfg_d       : u8,  // invert output bit / variant flag
	is_output   : u8,  // 1 = participates in pre-observation readout vote
}

Mb4_Edge :: struct {
	edge_id     : u16,
	src         : u8,
	dst         : u8,
	port_kind   : Mb4_Port_Kind,
	delay       : u8,  // 0 = same-tick forward (when src < dst), 1..7 = explicit delay buffer
	weight      : i8,  // -1 or +1 (0 invalid)
	is_feedback : u8,
	cond_gate   : u8,  // 0 = unconditional, 1 = require src.gate == 1, 2 = require src.gate == 0
}

Mb4_Graph :: struct {
	n_nodes      : u8,
	n_edges      : u8,
	next_inst_id : u16,
	next_edge_id : u16,
	nodes        : [MAX_NODES]Mb4_Node,
	edges        : [MAX_EDGES]Mb4_Edge,
	readout_bias : u8,
}

// Pure read-only scratch buffer used strictly inside mb4_query_pre (NEVER mutates acquired state!)
Mb4_Query_Scratch :: struct {
	in_ports  : [MAX_NODES]Mb4_Port_Val,
	out_ports : [MAX_NODES]Mb4_Port_Val,
}

// Tarjan SCC & structural diversity telemetry
Mb4_Topology_Stats :: struct {
	n_nodes            : int,
	n_edges            : int,
	unique_tile_kinds  : int,
	max_same_kind      : int,
	unique_configs     : int,
	n_subgraphs        : int,
	n_distinct_periods : int,
	n_sccs             : int,
	n_nontrivial_sccs  : int,
	max_scc_size       : int,
	n_self_loops       : int,
	n_parallel_pairs   : int,
	n_convergent_nodes : int,
	n_shared_instances : int,
	n_feedback_edges   : int,
	has_multi_inst     : bool,
	has_hetero_repeat  : bool,
	valid              : bool,
}

Mb4_Scores :: struct {
	overall_pm        : int,
	hab_pm            : [NUM_HABITATS]int,
	donor_calls       : [NUM_DONORS]u64,
	ticks_run         : u64,
	edges_delivered   : u64,
	edges_consumed    : u64,
	delayed_delivered : u64,
	gated_skipped     : u64,
	state_changes     : u64,
	oscillations      : u64,
	convergences      : u64,
	divergences       : u64,
	readout_flips     : u64,
}

Mb4_Causal_Report :: struct {
	baseline_pm          : int,
	total_nodes          : int,
	state_changing_nodes : int,
	pred_changing_nodes  : int,
	beneficial_nodes     : int,
	harmful_nodes        : int,
	max_benefit_pm       : int,
	deltas_pm            : [MAX_NODES]int,
	pred_flips           : [MAX_NODES]u64,
	state_diffs          : [MAX_NODES]bool,
}

// Validation errors for both live graphs and Cold-H snapshots
Mb4_Val_Err :: enum u8 {
	OK = 0,
	BAD_MAGIC,
	BAD_SIZE,
	BAD_NODE_COUNT,
	BAD_EDGE_COUNT,
	BAD_INDEX,
	BAD_PERIOD,
	BAD_DELAY,
	BAD_WEIGHT,
	BAD_SHARE_CONTRACT,
	BAD_PORT_CONTRACT,
	BAD_PENDING_SIGNAL,
}

// Declared port compatibility: every tile kind declares which output ports it produces
mb4_tile_out_ports :: proc "contextless" (k: Mb4_Tile_Kind) -> u8 {
	switch k {
	case .LST:  return PORT_MASK_BIT | PORT_MASK_WORD | PORT_MASK_MAG | PORT_MASK_GAIN | PORT_MASK_GATE
	case .QST3: return PORT_MASK_BIT | PORT_MASK_WORD | PORT_MASK_MAG | PORT_MASK_GAIN | PORT_MASK_GATE
	case .QST2: return PORT_MASK_BIT | PORT_MASK_WORD | PORT_MASK_MAG | PORT_MASK_GAIN | PORT_MASK_GATE
	case .SG2:  return PORT_MASK_BIT | PORT_MASK_MAG  | PORT_MASK_GAIN | PORT_MASK_GATE
	case .ACT:  return PORT_MASK_BIT | PORT_MASK_MAG  | PORT_MASK_GAIN | PORT_MASK_GATE
	case .XBAR: return PORT_MASK_BIT | PORT_MASK_WORD | PORT_MASK_MAG  | PORT_MASK_GATE
	case .CHR:  return PORT_MASK_BIT | PORT_MASK_WORD | PORT_MASK_MAG  | PORT_MASK_GAIN | PORT_MASK_GATE
	case .HM:   return PORT_MASK_BIT | PORT_MASK_MAG  | PORT_MASK_GAIN | PORT_MASK_GATE
	case .CRD:  return PORT_MASK_BIT | PORT_MASK_MAG  | PORT_MASK_GAIN | PORT_MASK_GATE
	case .HOLO: return PORT_MASK_BIT | PORT_MASK_WORD | PORT_MASK_MAG  | PORT_MASK_GAIN | PORT_MASK_GATE
	case .PAL:  return PORT_MASK_BIT | PORT_MASK_WORD | PORT_MASK_MAG  | PORT_MASK_GATE
	case .WV:   return PORT_MASK_BIT | PORT_MASK_MAG  | PORT_MASK_GAIN | PORT_MASK_GATE
	}
	return 0
}

mb4_port_bit :: #force_inline proc "contextless" (p: Mb4_Port_Kind) -> u8 {
	return u8(1) << u8(p)
}

mb4_edge_port_compatible :: proc "contextless" (src_kind: Mb4_Tile_Kind, pk: Mb4_Port_Kind) -> bool {
	return (mb4_tile_out_ports(src_kind) & mb4_port_bit(pk)) != 0
}

// Validate complete graph structure, indices, periods, delays, weights, sharing & port contracts!
mb4_validate_graph :: proc "contextless" (g: ^Mb4_Graph) -> Mb4_Val_Err {
	if g.n_nodes == 0 || int(g.n_nodes) > MAX_NODES { return .BAD_NODE_COUNT }
	if int(g.n_edges) > MAX_EDGES { return .BAD_EDGE_COUNT }
	n := int(g.n_nodes)

	slot_kind: [MAX_NODES]u8
	slot_seen: [MAX_NODES]bool
	grp_kind:  [MAX_SHARE_GROUPS]u8
	grp_seen:  [MAX_SHARE_GROUPS]bool

	for i in 0 ..< n {
		nd := g.nodes[i]
		if int(nd.tile_kind) >= NUM_DONORS { return .BAD_INDEX }
		if int(nd.state_slot) >= MAX_NODES { return .BAD_INDEX }
		if nd.period != 1 && nd.period != 2 && nd.period != 4 && nd.period != 8 && nd.period != 16 {
			return .BAD_PERIOD
		}
		sl := int(nd.state_slot)
		if slot_seen[sl] && slot_kind[sl] != u8(nd.tile_kind) {
			return .BAD_SHARE_CONTRACT
		}
		slot_seen[sl] = true
		slot_kind[sl] = u8(nd.tile_kind)
		if nd.share_group > 0 {
			if int(nd.share_group) >= MAX_SHARE_GROUPS { return .BAD_SHARE_CONTRACT }
			sg := int(nd.share_group)
			if grp_seen[sg] && grp_kind[sg] != u8(nd.tile_kind) {
				return .BAD_SHARE_CONTRACT
			}
			grp_seen[sg] = true
			grp_kind[sg] = u8(nd.tile_kind)
		}
	}

	for e in 0 ..< int(g.n_edges) {
		ed := g.edges[e]
		if int(ed.src) >= n || int(ed.dst) >= n { return .BAD_INDEX }
		if int(ed.delay) >= MAX_DELAY { return .BAD_DELAY }
		if ed.weight != 1 && ed.weight != -1 { return .BAD_WEIGHT }
		if int(ed.port_kind) > 4 { return .BAD_PORT_CONTRACT }
		if !mb4_edge_port_compatible(g.nodes[ed.src].tile_kind, ed.port_kind) {
			return .BAD_PORT_CONTRACT
		}
	}
	return .OK
}
