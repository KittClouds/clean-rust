package cbwa_v2

import "core:mem"

MAX_CLOCK_SLOTS   :: 16
MAX_SPILL_WORDS   :: 4   // Exact reachability words for small N <= 256
MAX_MAT_R         :: 4
MAX_MAT_M         :: 4
MAX_DECAY_BUCKETS :: 64

// ── Errors ────────────────────────────────────────────────────────────────────

Clock_Error :: enum u8 {
	None                    = 0,
	Spillover_Cap_Exceeded  = 1,
	Causal_Cut_Invalid      = 2,
	Event_Order_Invalid     = 3,
	History_Reclaim_Refused = 4,
	History_Generation_Mismatch = 5,
}

Solver_Error :: enum u8 {
	None                    = 0,
	Count_Overflow          = 1,
	Budget_Exhausted        = 2,
	Unsupported_Var_Count   = 3,
	Invalid_Formula         = 4,
	No_Conditioned_Worlds   = 5,
}

Sat_Status :: enum u8 {
	Unsatisfiable = 0,
	Satisfiable   = 1,
	Unresolved    = 2,
}

Distinction_Origin :: enum u8 {
	Unknown,
	Current_State_Aliasing,
	Historical_Continuation_Divergence,
}

Decay_Flag :: enum u8 {
	None                     = 0,
	Decay_Precision_Degraded = 1,
}

// ── Provenance Boolean Algebra B(X, C, L) ─────────────────────────────────────

Var_Id     :: distinct u16
Formula_Id :: distinct u32

Literal :: struct {
	var_idx: u16,
	negated: bool,
}

Clause :: [dynamic]Literal

Choice_Partition :: struct {
	start_var: u16,
	count:     u16,
}

Xor_Eq :: struct {
	mask: u64, // bit i = var i (up to 64 vars per component)
	rhs:  bool,
}

Provenance_Formula_Kind :: enum u8 {
	Const_True  = 0,
	Const_False = 1,
	Var         = 2,
	And         = 3,
	Or          = 4,
	Not         = 5,
}

Formula_Node :: struct {
	kind:    Provenance_Formula_Kind,
	var_idx: u16,
	left:    u32,
	right:   u32,
}

Auth_State :: enum u8 {
	System_Contradiction = 0,
	Auth_Proven          = 1,
	Auth_Contingent      = 2,
	Orphaned             = 3,
	Conflict_Quarantined = 4,
	Solver_Unresolved    = 5,
}

Variable_Role :: enum u8 {
	World_Root = 0,
	Nuisance   = 1,
}

Root_Metadata :: struct {
	role:      Variable_Role,
	origin_id: u64, // stable trusted assertion identity; 0 means unbound
}

Origin_Binding :: struct {
	origin_id: u64,
	var_idx:   u16,
}

Model_Count_Bounds :: struct {
	lower:      u128,
	upper:      u128,
	upper_is_saturated: bool,
	exact:      bool,
	work_budget: u64,
	status:     Solver_Error,
}

Probability_Interval :: struct {
	lower:     f64,
	upper:     f64,
	exact:     bool,
	work_budget: u64,
	status:    Solver_Error,
}

// ── Hybrid Causal Clock (Prefix-Count + Epoch-Scoped Dynamic Spillover) ───────

Causal_Clock :: struct {
	slots:     [MAX_CLOCK_SLOTS]u32,
	history_generation: u32,
	epoch_id:  u32,
	has_spill: bool,
	spill_id:  i32,     // globally unique spill ID; admission cap is epoch-scoped
	spill_anc: []u64,   // exact ancestry bitset over globally unique spill IDs
}

// ── Exact i128 Matrix & Double-Double (TwoSum) Decay ──────────────────────────

Mat_I128 :: struct {
	r:    int,
	m:    int,
	data: [MAX_MAT_R][MAX_MAT_M]i128,
}

Double_Double :: struct {
	hi: f64,
	lo: f64,
}

Decay_Eval_Result :: struct {
	data:      [MAX_MAT_R][MAX_MAT_M]f64,
	data_dd:   [MAX_MAT_R][MAX_MAT_M]Double_Double,
	kappa:     f64,
	flag:      Decay_Flag,
}

// ── Event & Epoch State ───────────────────────────────────────────────────────

Event_Kind :: enum u8 {
	Epistemic = 0,
	Physical  = 1,
}

Cbwa_Event :: struct {
	id:          u32,
	stream_id:   u16,
	kind:        Event_Kind,
	psi_node:    u32,
	entity_key:  u64,
	family_id:   u64,
	root_var:    u16,
	height:      u32, // causal height: 0 for roots, 1 + max(parent.height)
	lambda:      f64,
	mat:         Mat_I128,
	vec_a:       [16]f32,
	vec_dim:     int,
	clock:       Causal_Clock,
	parents:     [dynamic]u32,
	reach_words: []u64,    // dynamic exact down-set words for poset finalization
	z_raw:       Mat_I128, // immutable raw sum over down(i)
	epoch_id:    u32,
	r_mask:      u64, // state bits read by event
	w_mask:      u64, // state bits written by event
	guard_mask:  u64, // guard bits if law-derived
}

// ── Warm Query Scratch (Zero Steady-State Allocations) ────────────────────────

Query_Scratch :: struct {
	seen_heights: [128]u32,
	height_mats:  [128]Mat_I128,
	height_count: int,
}

// ── Conditioning State ────────────────────────────────────────────────────────

Conditioning_State :: struct {
	num_vars:   u16,
	var_meta:   [dynamic]Root_Metadata,
	origins:    [dynamic]Origin_Binding,
	partitions: [dynamic]Choice_Partition,
	clauses:    [dynamic]Clause,
	xor_eqs:    [dynamic]Xor_Eq,
	nodes:      [dynamic]Formula_Node,
	allocator:  mem.Allocator,
}
