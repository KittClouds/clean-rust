package autophonia_a001

// ============================================================================
// AUTOPHONIA-A001 · Organism 04 of The Plastineer Pentad
//   "The machine grows the architecture of its own reasoning."
//   Ancestry: Polyphonia (Lacey) + Symbiont/Autopoiesis (Violet)
//
// First-principles standalone bare-metal integer organism:
//   - Separates Logical Dependency Graph G_L=(V,E_L) from Computational
//     Communication Graph G_C=(V,E_C) living inside a conserved 16x16 integer
//     permeability & flux lattice (K_e in [2..112], monotonicity bound <= 1).
//   - Strictly unwired at t=0 (K_e = K_MIN = 2 cladding floor everywhere).
//   - Local regions (N=8) CANNOT peek at other regions' structs; compact
//     boundary constraint projections travel strictly as conserved integer
//     waves across the lattice (max_energy_ledger_err == 0 exact!).
//   - Zero direct reward for recurrence: only exact inference utility +
//     metabolic energy rent drive K_e reinforcement and decay.
//   - Cycle-aware global join guard prevents false global certifications on
//     pairwise-consistent / globally-UNSAT cyclic constraint systems.
//
// Constraints:
//   - Zero floats, zero `do`, zero `/` or `%` in src/*.odin
//   - <= 64 KiB total struct with 100% of auxiliary storage charged inside!
//   - Zero warm heap allocations, zero frozen donor modifications
//
// Authority: proposed · Qualification: HOLD · Review: ai_only_self_audit
// ============================================================================

AUTO_MAGIC :: u32(0x4155_5431) // "AUT1"

// Conserved 16x16 lattice constants (exact monotonicity bound: 4 * 112 / 512 = 0.875 <= 1.0!)
AUTO_N         :: 16
AUTO_CELLS     :: AUTO_N * AUTO_N // 256
AUTO_K_MIN     :: i16(2)          // insulating cladding floor (after metabolic decay)
AUTO_K_VIRGIN  :: i16(24)         // unwired isotropic virgin living tissue (too weak for steady E=256!)
AUTO_K_MAX     :: i16(112)        // max permeability (4*112/512 = 7/8 <= 1 exact!)
AUTO_K_SHIFT   :: u32(9)          // divide by 512 via >> 9
AUTO_DAMP_SH   :: u32(5)          // local damping shift (u >> 5, min 1 when u > 0)
AUTO_NUM_REG   :: 8               // 8 local reasoning regions (each owns 3-bit domain 0..7)
AUTO_VALS      :: 8               // 2^3 local values per region -> 8-bit relation mask!
AUTO_MAX_PAIRS :: 28              // max undirected pairs among 8 regions (K_8 = 28)

// Global certification verdicts (explicit Belnap/join honesty!)
Auto_Verdict :: enum u8 {
	UNKNOWN                    = 0,
	GLOBAL_PROVEN              = 1, // verified exact global join non-empty & unique/consistent
	GLOBAL_UNSAT               = 2, // verified exact global join empty
	LOCAL_CONSISTENT_UNVERIFIED = 3, // cyclic G_C: local arc-consistency holds, global uncertified!
}

// Local Reasoning Region (128 B exact, cache-aligned)
// Each region v owns one 3-bit variable x_v in 0..7.
// Its possible-world set R_v is an exact 8-bit mask (bit val == 1 iff x_v = val is admissible).
Auto_Region :: struct {
	id:              u8,
	r_coord:         u8, // lattice row in 0..15
	c_coord:         u8, // lattice col in 0..15
	cadence_mask:    u8, // clock rate: 0=1x, 1=2x, 3=4x
	rel_mask:        u8, // live local possible-world mask R_v (bits 0..7)
	base_obs_mask:   u8, // directly observed local constraint mask
	last_valid_mask: u8, // only used in B4_STATEFUL_ACYCLIC control! (0 in stateless!)
	stateful_mode:   u8, // 0 = strictly stateless under occlusion, 1 = stateful register control
	clock_epoch:     u32,
	// Inbound wave buffer per sender (8 senders -> carries latest projected mask & sender epoch)
	rx_mask:         [AUTO_NUM_REG]u8,
	rx_epoch:        [AUTO_NUM_REG]u32,
	rx_amp:          [AUTO_NUM_REG]i32,
	// Rent & utility telemetry
	narrow_hits:     u32,
	tx_count:        u32,
	stale_dropped:   u32,
	pad:             [12]u8,
}

// Pairwise binary constraint on (u, v): compat[u_val] is an 8-bit mask of compatible v_vals!
Auto_Constraint :: struct {
	u:      u8,
	v:      u8,
	active: u8,
	pad:    u8,
	compat: [AUTO_VALS]u8, // bit b in compat[a] == 1 iff (x_u=a, x_v=b) is admissible
}

// Conserved 16x16 Integer Permeability & Wave Lattice (strict exact energy ledger!)
Auto_Lattice :: struct {
	hx:            [AUTO_N][AUTO_N]i16, // horizontal east edge K between (r,c) and (r,c+1)
	vy:            [AUTO_N][AUTO_N]i16, // vertical south edge K between (r,c) and (r+1,c)
	u:             [AUTO_N][AUTO_N]i32, // current non-negative integer wave energy at (r,c)
	u_next:        [AUTO_N][AUTO_N]i32, // next-tick wave energy
	tag:           [AUTO_N][AUTO_N]u8,  // dominant wave source tag (0..7 = region, 0xFF = none)
	tag_next:      [AUTO_N][AUTO_N]u8,
	// Exact integer energy conservation ledger:
	//   E_injected == E_stored + E_damped + E_absorbed  (exact 0 drift!)
	e_injected:    i64,
	e_damped:      i64,
	e_absorbed:    i64,
	max_ledger_err: i64,
	neg_clamps:    u32,
	carve_events:  u32,
	decay_events:  u32,
	tick:          u32,
}

// Complete Charged Core Struct (100% of auxiliary storage charged inside, <= 64 KiB!)
Autophonia_Core :: struct {
	magic:          u32,
	tick:           u32,
	ops_billed:     u64,
	lat:            Auto_Lattice,
	regs:           [AUTO_NUM_REG]Auto_Region,
	// Logical constraints known locally at region endpoints (pair (u,v) stored at endpoints!)
	constraints:    [AUTO_MAX_PAIRS]Auto_Constraint,
	n_constraints:  u8,
	pad0:           [3]u8,
	// Active physical communication graph G_C adjacency matrix (derived strictly from live lattice K!)
	gc_adj:         [AUTO_NUM_REG][AUTO_NUM_REG]u8, // 0 = disconnected, 1 = active conduit
	gc_strength:    [AUTO_NUM_REG][AUTO_NUM_REG]i16,
	// Cycle detector & exact global join scratch (charged inside struct!)
	uf_parent:      [AUTO_NUM_REG]u8,
	join_assign:    [AUTO_NUM_REG]u8,
	join_support:   [AUTO_NUM_REG]u8, // bitmask of values participating in >=1 valid global solution
	join_solutions: u32,
	join_ops:       u64,
	has_cycle:      bool,
	verdict:        Auto_Verdict,
	pad1:           [6]u8,
}
#assert(size_of(Autophonia_Core) <= 65536)

// ---- Deterministic Helpers (zero floats, zero `/`, zero `%`) ----

auto_permille :: proc "contextless" (num, den: u64) -> u32 {
	if den == 0 || num == 0 { return 0 }
	scaled := num * 1000
	if scaled >= den * 1000 { return 1000 }
	lo: u64 = 0
	hi: u64 = 1000
	for lo < hi {
		mid := (lo + hi + 1) >> 1
		if mid * den <= scaled { lo = mid } else { hi = mid - 1 }
	}
	return u32(lo)
}

auto_fnv_init :: #force_inline proc "contextless" () -> u64 { return 0xcbf2_9ce4_8422_2325 }
auto_fnv_u64  :: #force_inline proc "contextless" (h, v: u64) -> u64 { return (h ~ v) * 0x0000_0100_0000_01b3 }

Auto_Rng :: struct { s: u64 }

auto_rng_seed :: #force_inline proc "contextless" (seed: u64) -> Auto_Rng {
	x := seed + 0x9e37_79b9_7f4a_7c15
	x = (x ~ (x >> 30)) * 0xbf58_476d_1ce4_e5b9
	x = (x ~ (x >> 27)) * 0x94d0_49bb_1331_11eb
	x = x ~ (x >> 31)
	if x == 0 { x = 1 }
	return Auto_Rng{s = x}
}

auto_rng_next :: #force_inline proc "contextless" (r: ^Auto_Rng) -> u64 {
	r.s += 0x9e37_79b9_7f4a_7c15
	z := r.s
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}

auto_pop8 :: #force_inline proc "contextless" (m: u8) -> u32 {
	x := m
	c: u32 = 0
	for x != 0 { x &= x - 1; c += 1 }
	return c
}

// ---- Crucible Report Structs (A1..A6) ----

A1_Modular_Report :: struct {
	monolith_ops:          u64,
	autophonia_ops:        u64,
	frozen_k_acc_pm:       u32,
	shuffled_gc_acc_pm:    u32,
	autophonia_acc_pm:     u32,
	intra_mean_k:          i32,
	inter_mean_k:          i32,
	max_ledger_err:        i64,
	ap1_ops_le_half:       bool,
	ok:                    bool,
}

A2_LocalShift_Report :: struct {
	monolith_recomp_ops:   u64,
	autophonia_recomp_ops: u64,
	c2_disturbed_regions:  u32, // MUST be 0!
	ratio_pm:              u32, // MUST be < 250 pm (< 25%)!
	exact_after_shift:     bool,
	ok:                    bool,
}

A3_CyclicFrust_Report :: struct {
	pairwise_all_nonempty: bool,
	true_global_unsat:     bool,
	naive_local_false_cert: bool, // naive local arc-consistency FAILS!
	auto_cycle_detected:   bool,
	auto_verdict:          u8,   // expect GLOBAL_UNSAT (2) after cycle-triggered exact join!
	auto_false_certs:      u32,  // MUST be 0!
	ok:                    bool,
}

A4_Occlusion_Report :: struct {
	// Zero direct recurrence reward! Strictly inference utility + metabolic rent!
	frozen_k_acc_pm:          u32,
	stateless_acyclic_acc_pm: u32,
	stateful_acyclic_acc_pm:  u32, // Lacey's explicit stateful-acyclic control!
	handwired_cycle_acc_pm:   u32,
	autophonia_acc_pm:        u32,
	emergent_cycle_formed:    bool,
	cycle_min_edge_k:         i32,
	max_ledger_err:           i64,
	ap4_beats_frozen_acyc:    bool,
	ok:                       bool,
}

A5_SkewedClock_Report :: struct {
	unaligned_false_contrad: u32,
	aligned_false_contrad:   u32,
	stale_waves_dropped:     u32,
	final_exact_match:       bool,
	transfer_cold_ticks:     u32,
	transfer_warm_ticks:     u32,
	ap5_transfer_ge_30pct:   bool,
	ok:                      bool,
}

A6_DenseK8_Report :: struct {
	// Honest Achilles' Heel stress test: dense K_8 coupling MUST exceed monolith ops!
	monolith_ops:         u64,
	autophonia_ops:       u64,
	auto_exact_ok:        bool,
	auto_exceeds_monolith: bool, // Honest negative boundary (A-P6)!
	crossover_edges:      u32,   // edge count where distributed crosses monolith
	ok:                   bool,
}

Autophonia_Full_Report :: struct {
	magic:         u32,
	core_bytes:    u32,
	a1:            A1_Modular_Report,
	a2:            A2_LocalShift_Report,
	a3:            A3_CyclicFrust_Report,
	a4:            A4_Occlusion_Report,
	a5:            A5_SkewedClock_Report,
	a6:            A6_DenseK8_Report,
	passed_cnt:    u32,
	all_ok:        bool,
	origin_root:   u64,
}
