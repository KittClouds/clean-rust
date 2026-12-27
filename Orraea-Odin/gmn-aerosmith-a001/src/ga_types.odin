package gmn_aerosmith_a001

// ============================================================================
// GMN-AEROSMITH-A001 · "I Don't Wanna Miss a Thing"
//   Full GMN Scaling & Signaling Sweep x Tubulina-Only Wire Replacement x
//   One-of-Each Wire Zoo x 64 Wild Random Spaghetti / Nested / 3D-Dorsal /
//   Perpendicular / Multi-CAP / CAP-on-CAP Configs!
//
// Standalone bare-metal integer Odin:
//   - Zero floating-point arithmetic, zero `do`, zero `/` or `%` in src/*.odin
//   - Zero external `../../` donor imports (all prior labs untouched!)
//   - Exact 0-drift conservation ledger on every GOO/Mycelium lattice run
//   - Real integer physics for ALL 5 wire substrates (GOO/Mycelium, Tubulina v2
//     13-protofilament helical Kinesin/Dynein + RULE_BEST + GTP islands,
//     Chiralia 4-phase RLBL Floquet edge, Holonomia Q_8 gauge, Elitzur Zeno)
//
// Authority: proposed · Qualification: HOLD · Review: ai_only_self_audit
// ============================================================================

GA_MAGIC       :: u32(0x474D_4E41) // "GMNA"
GA_N           :: 16
GA_K_MIN       :: i16(2)
GA_K_VIRGIN    :: i16(24)
GA_K_MAX       :: i16(112) // 4*112/512 = 7/8 <= 1 exact monotonicity!
GA_K_SHIFT     :: u32(9)
GA_DAMP_SH     :: u32(5)
GA_RX_THRESH   :: i32(3)

// Real Tubulina v2 cylinder constants (13 protofilaments, 3-start helical seam!)
TB_N_PROTO     :: 13
TB_SEAM_SHIFT  :: 3
TB_MAX_LEN     :: 48
TB_MAX_MOTORS  :: 16

Wire_Kind :: enum u8 {
	GOO_MYCELIUM             = 0, // Diffusive K=2 clad GOO / PHYSIS
	TUBULINA_ONLY            = 1, // 13-protofilament helical Kinesin/Dynein + RULE_BEST + GTP islands
	CHIRALIA_ONLY            = 2, // 4-phase RLBL 1-way Floquet topological edge wire
	ONE_OF_EACH_ZOO          = 3, // 1 GOO + 1 Tubulina + 1 Chiralia + 1 Holonomia + 1 Elitzur + 1 Axon
	TUBULINA_INSIDE_MYCELIUM = 4, // Nested hybrid: Tubulina spine embedded inside K=2 clad GOO!
	RANDOM_PER_EDGE_MIX      = 5, // Every edge rolls its own random substrate from all 5 physics!
}

Cluster_Layout :: enum u8 {
	SPARSE_CLUSTERS_1W = 0, // 2-3 sparse clusters bridged by 1 wire
	RUSSIAN_DOLL_NEST  = 1, // Organ inside cluster inside mycelium shell inside outer ring
	STACK_3D_SANDWICH  = 2, // Floor 0 organs, Floor 1 Tubulina highway, Floor 2 Dorsal CAP
	DORSAL_PERP_CROSS  = 3, // Dorsal CAP on top + Perpendicular CAP across lag axis
	BRIDGE_ISLANDS     = 4, // Disconnected organ islands talking ONLY through Dorsal CAP!
	BRAIDED_HELIX      = 5, // Counter-propagating braided rings around central GOO core
	STAR_ORBITAL       = 6, // Peripheral organs orbiting hollow CAP ring + sparse chords
	ERDOS_SPAGHETTI    = 7, // Wild random sparse spaghetti graph (deg 1..4, random shortcuts)
}

Cap_Mode :: enum u8 {
	NO_CAP              = 0,
	SINGLE_DORSAL       = 1,
	DUAL_DORSAL         = 2,
	PERPENDICULAR       = 3,
	NESTED_MICRO_CAPS   = 4, // 7 micro-CAPs nested inside organs
	COMPETING_DUAL_CAPS = 5, // 2 CAPs competing over overlapping organ subsets!
	COOP_TRIAD_CAPS     = 6, // 3 CAPs linked by a dorsal Tubulina super-highway!
	CAP_ON_CAP_META     = 7, // Hierarchical Meta-CAP sitting ON TOP of 2 sub-CAPs!
}

Cap_Route :: enum u8 {
	DIRECT_DORSAL_TAP   = 0,
	KINESIN_UP_DYNEIN_DN = 1, // Organs ship state UP via Kinesin, CAP ships predictions DOWN via Dynein!
	RESIDUAL_BOOST_ONLY = 2, // Only E = C - G prediction errors ride the wires!
	ELITZUR_SILENT_POLL = 3, // CAP polls scar-sensitive organs via low-scar Zeno probes!
	QUORUM_SYMBIO_LOCK  = 4, // CAP commits only when >= 2 distinct wire physics agree!
}

// ---- Conserved 16x16 GOO/Mycelium Lattice ----
GA_Lattice :: struct {
	hx:             [GA_N][GA_N]i16,
	vy:             [GA_N][GA_N]i16,
	u:              [GA_N][GA_N]i32,
	u_next:         [GA_N][GA_N]i32,
	e_injected:     i64,
	e_damped:       i64,
	e_absorbed:     i64,
	max_ledger_err: i64,
	neg_clamps:     u32,
	scars:          u32,
	tick:           u32,
}

// ---- Real Tubulina v2 13-Protofilament Helical Track ----
TB_Motor_Kind :: enum u8 {
	KINESIN = 0, // + direction (z += 1)
	DYNEIN  = 1, // - direction (z -= 1)
}

TB_Motor :: struct {
	kind:      TB_Motor_Kind,
	p:         u8,   // protofilament 0..12
	z:         u8,   // longitudinal dimer position 0..tip_len-1
	active:    bool,
	delivered: bool,
	payload:   u16,
}

TB_Track :: struct {
	occupied:  [TB_N_PROTO]u64,
	tau:       [TB_N_PROTO]u64, // roadblocks (block Kinesin, sidestepped by POLICY_BEST!)
	gtp_mask:  u64,             // 5 tip-clustered GTP islands stopping catastrophe storms
	tip_len:   int,
	motors:    [TB_MAX_MOTORS]TB_Motor,
	n_motors:  int,
	moves:     u32,
	waiting:   u32,
	sidesteps: u32,
	ticks:     u32,
}

// ---- Arena 1: GMN Scaling & All 6 Signaling Characteristics ----
Sig_Row :: struct {
	substrate_id:      u8,  // 0=GOO_UNCLAD, 1=GOO_CLAD_K2, 2=GOO_RELAY, 3=TUBULINA_ONLY, 4=ONE_OF_EACH_ZOO
	reach_d4_pm:       u32, // delivery/fidelity at d=4
	reach_d8_pm:       u32, // at d=8
	reach_d16_pm:      u32, // at d=16
	reach_d31_pm:      u32, // at d=31
	stealth_eff_pm:    u32, // zero-scar stealth efficiency
	stealth_scars:     u32, // MUST be 0 for stealth winners
	xtalk_isol_pm:     u32, // 1000 pm = 0% crosstalk at sep=1
	prbs15_t24_ok_pm:  u32, // PRBS-15 bitrate accuracy at T_bit=24
	crater_storm_pm:   u32, // survival under crater/Tau/catastrophe storm
	famine_wake_pm:    u32, // survival after 2,000-tick famine (without vs with CAP)
	order_q8_ok:       bool, // preserves non-Abelian AB != BA under RAM scramble!
	max_ledger_err:    i64,
}

Arena1_Signaling_Report :: struct {
	rows:            [5]Sig_Row,
	goo_d31_wall:    bool, // unclad/unrelayed GOO dies at d=31 while Tubulina & Zoo reach 1000 pm!
	tub_clean_reach: bool, // Tubulina reaches d=31 with 0 exponential attenuation!
	zoo_all_round:   bool, // One-of-Each Zoo passes crater + stealth + order + d=31!
	max_ledger_err:  i64,
	ok:              bool,
}

// ---- Arena 2: Exact Structural Placement Comparison (GOO vs Tubulina-Only vs Zoo) ----
Placement_Row :: struct {
	wire_kind:     Wire_Kind,
	cap_mode:      Cap_Mode,
	all_score_pm:  u32, // mean across R0..R4 (excluding R5 random null!)
	r0_clean_pm:   u32,
	r1_storm_pm:   u32,
	r2_crater_pm:  u32,
	r3_lag_ord_pm: u32,
	r4_famine_pm:  u32,
	r5_null_pm:    u32, // MUST hover near 125 pm (1/8 chance) — anti-cheating null trap!
	energy_cost:   u32,
}

Arena2_Matrix_Report :: struct {
	rows:                [18]Placement_Row, // 3 wire families x 6 placements
	goo_mean_pm:         u32,
	tub_mean_pm:         u32,
	zoo_mean_pm:         u32,
	best_row_idx:        u32,
	null_trap_clean_ok:  bool,
	ok:                  bool,
}

// ---- Arena 3: 64 Wild Random Aerosmith Configs (W00 .. W63) ----
Wild_Config :: struct {
	id:            u8,
	seed:          u64,
	wire_kind:     Wire_Kind,
	layout:        Cluster_Layout,
	cap_mode:      Cap_Mode,
	cap_route:     Cap_Route,
	n_wires:       u8, // sparse 1..4 explicit links (or 15 for dense control)
	n_caps:        u8, // 0, 1, 2, 3, 4, 7
	edge_mask:     u32, // sparse random graph topology bitmask over 7 organs (21 possible edges)
	edge_wires:    [21]u8, // per-edge wire physics when RANDOM_PER_EDGE_MIX!
	// Measured outcomes across 6 regimes (R0..R5)
	all_score_pm:  u32,
	r0_clean_pm:   u32,
	r1_storm_pm:   u32,
	r2_crater_pm:  u32,
	r3_lag_ord_pm: u32,
	r4_famine_pm:  u32,
	r5_null_pm:    u32,
	energy_cost:   u32,
	pareto_eff:    u32, // (all_score_pm * 100) / max(1, energy_cost) via integer binsearch!
	tub_sidesteps: u32,
	bit_repairs:   u32,
	cap_rehyds:    u32,
}

Arena3_Wild64_Report :: struct {
	configs:             [64]Wild_Config,
	top10_idx:           [10]u8,
	bottom5_idx:         [5]u8,
	best_overall_idx:    u8,
	best_pareto_idx:     u8,
	best_storm_idx:      u8,
	best_crater_idx:     u8,
	best_lag_order_idx:  u8,
	best_famine_idx:     u8,
	// Main effects by wire substrate (mean all_score_pm across the 64 configs)
	mean_by_wire:        [6]u32,
	count_by_wire:       [6]u32,
	// Main effects by CAP mode
	mean_by_cap:         [8]u32,
	count_by_cap:        [8]u32,
	// Main effects by CAP routing protocol
	mean_by_route:       [5]u32,
	count_by_route:      [5]u32,
	// Main effects by cluster/nesting layout
	mean_by_layout:      [8]u32,
	count_by_layout:     [8]u32,
	null_trap_all_ok:    bool,
	max_ledger_err:      i64,
	ok:                  bool,
}

Aerosmith_Full_Report :: struct {
	magic:       u32,
	arena1:      Arena1_Signaling_Report,
	arena2:      Arena2_Matrix_Report,
	arena3:      Arena3_Wild64_Report,
	total_ops:   u64,
	all_ok:      bool,
	origin_root: u64,
}

// ---- Deterministic Integer Helpers (zero floats, zero `/`, zero `%`) ----

ga_div_u64 :: proc "contextless" (num, den: u64) -> u64 {
	if den == 0 || num == 0 { return 0 }
	q: u64 = 0
	r: u64 = 0
	for i := 63; i >= 0; i -= 1 {
		r = (r << 1) | ((num >> u32(i)) & 1)
		if r >= den {
			r -= den
			q |= (u64(1) << u32(i))
		}
	}
	return q
}

ga_permille :: proc "contextless" (num, den: u64) -> u32 {
	if den == 0 || num == 0 { return 0 }
	scaled := num * 1000
	if scaled >= den * 1000 { return 1000 }
	return u32(ga_div_u64(scaled, den))
}

ga_xorshift64 :: proc "contextless" (s: ^u64) -> u64 {
	x := s^
	if x == 0 { x = 0x9E37_79B9_7F4A_7C15 }
	x ~= (x << 13)
	x ~= (x >> 7)
	x ~= (x << 17)
	s^ = x
	return x
}

ga_fnv_init :: #force_inline proc "contextless" () -> u64 { return 0xcbf2_9ce4_8422_2325 }
ga_fnv_u64  :: #force_inline proc "contextless" (h, v: u64) -> u64 { return (h ~ v) * 0x0000_0100_0000_01b3 }

ga_popcount32 :: proc "contextless" (x: u32) -> u32 {
	v := x
	c: u32 = 0
	for i in u32(0) ..< 32 {
		if (v & (u32(1) << i)) != 0 { c += 1 }
	}
	return c
}
