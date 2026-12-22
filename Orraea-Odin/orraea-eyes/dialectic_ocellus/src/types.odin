package dialectic_ocellus

// ============================================================================
// Eye V: dialectic_ocellus — Core Types (cache-aligned, zero heap pointers)
// ============================================================================

MAX_PROPS        :: 8
MAX_VS_STATES    :: 64
MAX_VS_CLASSES   :: 8
MAX_VS_PROBES    :: 16
MAX_LP_PLAYERS   :: 7
MAX_LP_CONSTR    :: 23
MAX_MONOID_SIZE  :: 64
MAX_GRAM_DIM     :: 8
MAX_SCOUT_DIM    :: 64

COST_SCALE_MILLI :: i64(1000)

// Probe cost billing (Law 3: explicit physical cost, never free).
COST_PRISM_ADJUDICATE :: u32(1)
COST_DISCLOSURE_STEP  :: u32(2)
COST_ARIADNE_DEPTH2   :: u32(16)
COST_LP_CERTIFY       :: u32(12)
COST_HOLONOMY_CHECK   :: u32(4)
COST_EPICYCLE_DIAG    :: u32(8)
COST_POLARITY_CHECK   :: u32(2)

Dialectic_Error :: enum u8 {
	None,
	Non_Finite_Input,
	Invalid_Parameter,
	Dimension_Mismatch,
	Division_By_Zero,
	Singular_System,
	Infeasible_LP,
	LP_Iteration_Limit,
	Disclosure_Exhausted,
	Split_Secret_Leak,
	Refused_Three_Chain_Cycle,
	Regularity_Contract_Violated,
	Refused_Polarity_Veto,
	Refused_Mandatory_Evasion,
	Unanchored_Physical_Authority,
}

// Exact 4-byte packed witness evidence (Blade 1).
Optic_Evidence :: struct {
	support_mask: u8,
	oppose_mask:  u8,
	valid_mask:   u8,
	suspect_mask: u8,
}
#assert(size_of(Optic_Evidence) == 4)

// 64-byte cache-aligned normalized proposition identity (Blade 1).
Proposition_Key :: struct #align(64) {
	prop_id:          u64,
	subject_a:        u64,
	subject_b:        u64,
	temporal_scope:   u64,
	intervention_ctx: u64,
	obs_semantics:    u64,
	gen_epoch:        u64,
	origin_root:      u64,
}
#assert(size_of(Proposition_Key) == 64)
#assert(align_of(Proposition_Key) == 64)

Prop_Relation :: enum u8 {
	Same_Proposition,
	Modal_Complementarity,
	Distinct_Proposition,
	Invalid_Excluded,
}

Disclosure_Interval :: struct {
	lo_microbits: u64,
	hi_microbits: u64,
	saturated:    bool,
	secret_leak:  bool,
}

// Exact 64-state version space (Blade 2 — zero floats, zero divisions).
Version_Space_64 :: struct #align(64) {
	mask:         u64,
	class_mask:   [MAX_VS_CLASSES]u64,
	n_states:     u8,
	n_classes:    u8,
	_pad:         [6]u8,
}
#assert(align_of(Version_Space_64) == 64)

// Binary or ternary probe descriptor over Version_Space_64.
Probe_Def :: struct {
	outcome_mask:  [3]u64, // partitions of surviving states (max 3 outcomes)
	n_outcomes:    u8,
	_pad:          [7]u8,
	cost_milli:    i64,    // cost per unit probability mass in 1/1000 units
	destroys_mask: u16,    // bits of other probes permanently destroyed by running this probe
	_pad2:         [6]u8,
}

Ariadne_Verdict_Kind :: enum u8 {
	Probe_Selected,
	No_Immediate_Decision_Gain,
	Seal_Horizon_Active_Gap,
	Stay_Blind_Rent_Optimal,
	Already_Resolved,
}

// Noncommutative Irreversible Interface Monoid (M, H):
// compose(m1, m2) = (m2 o m1, h1 | preimage(m1, h2)).
Interface_Monoid :: struct #align(64) {
	map_to:   [MAX_MONOID_SIZE]u8,
	hazards:  u64,
	n_states: u8,
	_pad:     [7]u8,
}
#assert(align_of(Interface_Monoid) == 64)

// Holonomy triangle classification (Blade 4).
Holonomy_Status :: enum u8 {
	Flat_Anchored,
	Flat_Unanchored,        // Coherent Liar Guard — refused physical authority!
	Bloated_Lossy,          // Returns exact ghost_alias_mask
	Broken_Contradict,      // Belnap .Contested
	Refused_Three_Chain,    // three_chains_cycle paradox refusal
}

Holonomy_Result :: struct {
	status:           Holonomy_Status,
	round_trip_mask:  u64,
	ghost_alias_mask: u64,
	physical_allowed: bool,
}

// Epicycle & Gauge-Minimized Obstruction classification (Blade 5).
Obstruction_Kind :: enum u8 {
	None,
	G0_Coordinate_Shift,
	G1_Parameter_Shift,
	G2_Lacuna_Context,
	G3_Bilinear_Interior,
}

Epicycle_State :: struct #align(64) {
	kind:              Obstruction_Kind,
	schur_pd_ok:       bool,
	_pad:              [6]u8,
	mixed_diff:        f64,
	affine_mult_a:     f64,
	lacuna_context_id: u64,
	residual_norm:     f64,
	i_eff_before:      f64,
	i_eff_after:       f64,
}
#assert(size_of(Epicycle_State) == 64)
#assert(align_of(Epicycle_State) == 64)

// Polarity restrictor bits (Blade 6 — downward-monotone restrictors).
RESTRICTOR_NOT    :: u32(1 << 0)
RESTRICTOR_NEVER  :: u32(1 << 1)
RESTRICTOR_ONLY   :: u32(1 << 2)
RESTRICTOR_UNLESS :: u32(1 << 3)
RESTRICTOR_EXCEPT :: u32(1 << 4)
RESTRICTOR_BEFORE :: u32(1 << 5)
RESTRICTOR_AFTER  :: u32(1 << 6)
RESTRICTOR_ALL    :: u32(0x7F)

Polarity_Commit :: struct {
	restrictor_mask:  u32,
	mandatory_mask:   u32,
	optional_mask:    u32,
	clause_count:     u32,
	mdl_bits:         f64,
	generality_score: f64,
}
#assert(size_of(Polarity_Commit) == 32)
