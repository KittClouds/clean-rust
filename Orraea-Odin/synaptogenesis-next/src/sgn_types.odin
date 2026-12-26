package synaptogenesis_next

// ============================================================================
// SYNAPTOGENESIS-NEXT (PALINGENESIS) · Autonomous Continual Learning Arena
// Unites:
//   - VERNALIS     : Independent synaptic/structural/contextual plasticity,
//                    per-component cryostasis, LIVE CONSUMED QST3 + LST!
//   - PALINGENESIS : Live standalone cap-a002 (exact additive C = F + E)
//   - POLYMORPHIA  : Algebraically separated additive-Z vs GF(2) languages
//   - ANAMNESIA    : Restoration BEFORE relearning (zero hidden regime IDs!)
//   - CYTOPLASMA   : Experimental transport-mediated plasticity resource ledger
//
// Zero floats, zero `do`, zero `/` or `%` inside src/*.odin (uses shifts/masks).
// Status: proposed / HOLD / ai_only_self_audit.
// ============================================================================

SGN_MAGIC        :: u32(0x5347_4E31) // "SGN1"
SGN_BANK_K       :: 4
SGN_M            :: 64
SGN_CLS          :: 8
SGN_NUM_HABITATS :: 20
SGN_NUM_ARMS     :: 6

Sgn_Rng :: struct { state: u64 }

sgn_rng_init :: #force_inline proc "contextless" (seed: u64) -> Sgn_Rng {
	return Sgn_Rng{state = seed ~ 0x9E37_79B9_7F4A_7C15}
}

sgn_rng_u64 :: #force_inline proc "contextless" (r: ^Sgn_Rng) -> u64 {
	r.state += 0x9E37_79B9_7F4A_7C15
	z := r.state
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

sgn_rng_mask :: #force_inline proc "contextless" (r: ^Sgn_Rng, mask: u64) -> u64 {
	return sgn_rng_u64(r) & mask
}

Sgn_Arm :: enum u8 {
	SP_ONLY          = 0, // Baseline: direct sparse Gda2_Sparse_64 (additive Z)
	VERNALIS_TRI     = 1, // Upgraded 3-plasticity bank (live consumed QST3 + LST + per-slot cryostasis!)
	PALINGENESIS_CAP = 2, // VERNALIS + live cap-a002 reversible C = F + E abstraction
	WALSH_GF2        = 3, // Pure live qst-v3 GF(2) signed+turned Walsh parity
	CYTOPLASMA       = 4, // Transport-mediated plasticity resource ledger vs direct global
	POLYMORPH_SELECT = 5, // Autonomous additive-Z vs GF(2) selector from admitted error history!
}

// Tunable discovery genome for the 605s+ search crucible (zero teacher hints!)
Sgn_Genome :: struct {
	arm            : Sgn_Arm,
	switch_margin  : u8, // 2..6 fewer misses in 16-tick window to wake dormant crystal
	act_miss_trig  : u8, // 3..8 misses to trigger wake/birth
	cooldown_ticks : u8, // 2..12 ticks between switches
	cryo_lock_hits : u8, // 2..8 consecutive hits to freeze component (per-component cryostasis!)
	step_gain      : u8, // 1..4 integer update gain
	cyto_budget    : u16, // initial plasticity tokens per run
	cyto_reclaim   : u8, // 0/1 reclaim unused tokens on dormancy
	cap_interval   : u8, // 16, 32, 64 ticks between autonomous CAP attempts
}

// CYTOPLASMA strict conservation ledger:
//   created == transferred + consumed + reclaimed + resident (checked!)
Sgn_Cyto_Ledger :: struct {
	created     : u64,
	transferred : u64,
	consumed    : u64,
	reclaimed   : u64,
	pool_global : i64,
	slot_tokens : [SGN_BANK_K]i64,
	starvations : u64,
	balanced    : bool,
}

Sgn_Metrics :: struct {
	overall_pm           : int,
	hab_pm               : [SGN_NUM_HABITATS]int,
	worst_hab_pm         : int,
	regret_total         : u64,
	restore_before_upd   : u64, // ANAMNESIA: recovered via dormant wake BEFORE corrective write!
	relearn_after_err    : u64,
	switches             : u64,
	births               : u64,
	cap_births           : u64,
	cap_reversals        : u64,
	cap_drifts           : u64,
	qst_switches         : u64,
	lst_melts            : u64,
	cryo_locked_hits     : u64,
	resident_bytes       : u32,
	work_ops             : u64,
	ticks_run            : u64,
	cyto_ledger_balanced : bool,
	cyto_starvations     : u64,
}

Sgn_Val_Err :: enum u8 {
	OK = 0,
	BAD_MAGIC,
	BAD_SIZE,
	BAD_ACTIVE_IDX,
	BAD_USED_SLOTS,
	BAD_CYTO_LEDGER,
}
