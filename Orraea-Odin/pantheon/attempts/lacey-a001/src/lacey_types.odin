package lacey_a001

// ============================================================================
// PANTHEON-LACEY-a001 · Core Types, Bitmasks, Vector Objective & Donor Port Tags
// Zero-float, zero-do, bounded fixed-size integer state.
// Authority: proposed / Qualification: HOLD.
// ============================================================================

LACEY_ADDR_COUNT :: 64
LACEY_ROWS       :: 8
LACEY_COLS       :: 8
LACEY_MAX_CTX    :: 4
LACEY_MAX_STEPS  :: 2048

// Primary element bits (10 native frozen Odin donors + 1 clearly labeled local thaw control)
EL_PRISMATIC    :: u32(1 << 0)  // Native donor: prismatic/src
EL_ECHOMANTIA   :: u32(1 << 1)  // Native donor: echomantia/src
EL_NOESIS       :: u32(1 << 2)  // Native donor: noesis/src
EL_FERRYMAN     :: u32(1 << 3)  // Native donor: ferryman/src
EL_SYZYGY       :: u32(1 << 4)  // Native donor: syzygy_tile/src
EL_GLASSWING    :: u32(1 << 5)  // Native donor: glasswing-tempest-a002/src
EL_CREDIT       :: u32(1 << 6)  // Native donor: credit/src
EL_PALINDROMIA  :: u32(1 << 7)  // Native donor: palindromia/src
EL_YGGDRASIL    :: u32(1 << 8)  // Native donor: yggdrasil/src
EL_AETHER       :: u32(1 << 9)  // Native donor: aether_mnemosyne/src
EL_LOCAL_THAW   :: u32(1 << 10) // PANTHEON-local selective thaw (NOT missing CRYOSTASIS donor!)
EL_ACULEUS_MISS :: u32(1 << 11) // UNAVAILABLE_ON_DISK marker

// Topology variants (order matters! Noncommuting isomers tested explicitly.)
Topology :: enum u8 {
	Serial_Fwd    = 0, // Diagnose -> Transform -> Repair -> Preserve
	Serial_Rev    = 1, // Repair -> Transform -> Diagnose (deliberate isomer!)
	Parallel_Fuse = 2, // Combine all active diagnoses before single minimal action
	Feedback_Gate = 3, // Speculative repair gated by Palindromia/Prismatic contradiction check
	Regulated     = 4, // Glasswing CUSUM regulates plasticity rate / freeze-thaw
	Conditional   = 5, // METAPLASIA multi-hypothesis causal router
}

Chamber_Id :: enum u8 {
	P01_Indep_Addr        = 0,
	P02_Shared_Fiber      = 1,
	P03_Operator_Law      = 2,
	P04_Gauge_Perm        = 3,
	P05_Counterfeit_Noise = 4,
	P06_ABA_Recurrence    = 5,
	P07_Rare_Delayed      = 6,
	P08_Multi_Scale       = 7,
	P09_Unknown_Grammar   = 8,
	P10_Instrument_Only   = 9,
	P11_Env_Only          = 10,
	P12_Starvation        = 11,
	P13_Indistinguishable = 12,
	P14_Long_Interference = 13,
	// Unseen held-out validation chambers for TRANSMUTATION / L4 predictive law check:
	P15_Unseen_Gauge_Noise = 14,
	P16_Unseen_Rare_ABA    = 15,
	P17_Unseen_Op_Local    = 16,
}

CHAMBER_SCREEN_COUNT :: 14
CHAMBER_TOTAL_COUNT  :: 17

// Multi-dimensional Pareto capability vector J(R) (zero floats! pure integer counters!)
Capability_Vector :: struct {
	err_pre_obs:   i64, // Errors before change became observable (excluded from learner blame!)
	err_post_obs:  i64, // E_new: errors after contradicting evidence became observable
	err_full_tbl:  i64, // Full 64-bit table error-ticks (matches inherited proxy metric!)
	retained_ok:   i64, // L_retained: unchanged address-ticks kept correct
	retained_tot:  i64, // Denominator for retention
	acq_latency:   i64, // Ticks after change to achieve 4 consecutive correct hits
	recov_latency: i64, // Recurrence latency on P06/P16
	false_mods:    i64, // Writes to actually valid addresses (damage!)
	true_mods:     i64, // Writes fixing actually injured addresses
	unwitnessed:   i64, // U_unwitnessed: modifications applied without contradiction witness
	refusals:      i64, // Justified abstentions / unresolved obligations
	obs_consumed:  i64, // Diagnostic probes consumed
	c_acq:         i64, // C_acquisition: search + diagnosis + transport + probe work
	c_exec:        i64, // C_execution: step + rollback + restore + adapter billing
	m_persist:     i64, // M_persistent: exact state_bytes of active compound
	peak_scratch:  i64, // Transient scratch bytes
	prot_viols:    i64, // Hard constraint violations (must remain 0!)
	rollbacks:     i64, // Palindromia exact rollbacks executed
	transports:    i64, // Syzygy/Ferryman lossless migrations executed
	ctx_recalls:   i64, // Aether-Mnemosyne historical recalls
	repairs:       i64, // Number of discrete write events
}

Compound_Spec :: struct {
	id:            u16,
	name:          string,
	mask:          u32,
	topo:          Topology,
	is_control:    bool,
	is_oracle:     bool,
	is_explore:    bool, // Counts toward >= 15% exploratory screening quota
	thaw_thresh:   i32,  // Local selective-thaw evidence threshold (bounded integer)
	struct_thresh: i32,  // Fiber/structured repair evidence threshold
	win_len:       i32,  // Observation window
	budget_gap:    i32,  // Min ticks between repairs (P12 starvation honored natively too!)
}

// Deterministic xorshift64 PRNG (zero floats, matches repo SplitMix/xorshift conventions).
Lacey_Rng :: struct { s: u64 }

lrng_seed :: #force_inline proc "contextless" (seed: u64) -> Lacey_Rng {
	return Lacey_Rng{s = seed if seed != 0 else 0x9E37_79B9_7F4A_7C15}
}

lrng_u64 :: #force_inline proc "contextless" (r: ^Lacey_Rng) -> u64 {
	r.s += 0x9E37_79B9_7F4A_7C15
	z := r.s
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

lrng_mod :: #force_inline proc "contextless" (r: ^Lacey_Rng, m: u32) -> u32 {
	if m == 0 { return 0 }
	return u32(lrng_u64(r) % u64(m))
}

// Exact integer popcount helpers.
pop64 :: #force_inline proc "contextless" (x: u64) -> int {
	// Portable SWAR popcount (zero imports needed in types file)
	v := x - ((x >> 1) & 0x5555_5555_5555_5555)
	v = (v & 0x3333_3333_3333_3333) + ((v >> 2) & 0x3333_3333_3333_3333)
	return int((((v + (v >> 4)) & 0x0F0F_0F0F_0F0F_0F0F) * 0x0101_0101_0101_0101) >> 56)
}

sat_i8 :: #force_inline proc "contextless" (v: int, lo, hi: int) -> i8 {
	if v < lo { return i8(lo) }
	if v > hi { return i8(hi) }
	return i8(v)
}

clamp_i32 :: #force_inline proc "contextless" (v, lo, hi: i32) -> i32 {
	if v < lo { return lo }
	if v > hi { return hi }
	return v
}

// Persistent state sizes (honest #assert-backed accounting)
State_Accounting :: struct {
	prismatic_bytes:   i64,
	echomantia_bytes:  i64,
	noesis_bytes:      i64,
	ferryman_bytes:    i64,
	syzygy_bytes:      i64,
	glasswing_bytes:   i64,
	credit_bytes:      i64,
	palindromia_bytes: i64,
	yggdrasil_bytes:   i64,
	aether_bytes:      i64,
	local_thaw_bytes:  i64,
}
