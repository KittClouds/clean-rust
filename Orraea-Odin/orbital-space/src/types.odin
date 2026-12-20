package orbital_space

// Clean-sheet orbital-space vocabulary. Authority is proposed; qualification is HOLD.
Entity_ID   :: distinct u64
Fiber_ID    :: distinct u64
Bundle_ID   :: distinct u32
Relation_ID :: distinct u32
Node_ID     :: distinct u32

Fiber_Kind :: enum u8 {
	Identity, Relationships, Location, Events, Temporal, Causal, Mechanical, Emotional,
	Political, Evidence, Provenance, Contradiction, Abstraction, Structural,
	Semantic_Context, Operational,
}

Lookup_Status :: enum u8 { Present, Absent, Incompatible_Bundle, Invalid_State }
Query_Mode    :: enum u8 { Quotient, Transport }
Holonomy_Status :: enum u8 { Valid_Tension, Tree_No_Holonomy_Authority, Invalid_Cycle }

Three_Cursor_Stamp :: struct {
	evidence_baseline_rev: u64,
	bound_transport_rev:   u64,
	query_cert_rev:        u64,
	gauge_rev:             u64,
	dependency_digest:     [32]u8,
	score_contract_id:     u32,
}

Error_Envelope :: struct {
	norm_drift_max:   f64,
	accumulated_bound: f64,
	renormalized:     bool,
}

Quat :: struct { w, x, y, u: f64 }
Complex :: struct { re, im: f64 }

Hopf_Anchor :: struct {
	entity: Entity_ID,
	bundle: Bundle_ID,
	base:   [64]f64,
	dim:    u32,
}

Hopf_Fiber :: struct {
	id:          Fiber_ID,
	entity:      Entity_ID,
	bundle:      Bundle_ID,
	z:           Quat,
	kind:        Fiber_Kind,
	strength:    f64,
	confidence:  f64,
	source_count: u32,
}

Hopf_Fiber_Edge :: struct {
	src, dst:    Node_ID,
	relation:   Relation_ID,
	rotor:      Quat,
	strength:   f64,
	evidence_count: u32,
	traversal_cost: f64,
	reverse_index:  u32,
}

Sheaf_Edge :: struct {
	src, dst: Node_ID,
	dim:      u32,
	a, b:     [4][4]f64,
}

Hopf_Cell :: struct { first_fiber, fiber_count, first_edge, edge_count: u32 }

Orbital_Bundle :: struct {
	id:       Bundle_ID,
	stamp:    Three_Cursor_Stamp,
	anchors:  [dynamic]Hopf_Anchor,
	fibers:   [dynamic]Hopf_Fiber,
	edges:    [dynamic]Hopf_Fiber_Edge,
	sheaves:  [dynamic]Sheaf_Edge,
}

Fiber_Lookup :: struct { fiber: Hopf_Fiber, status: Lookup_Status }
Fiber_Score_Result :: struct { score: f64, status: Lookup_Status }
Transport_Result :: struct { z: Quat, envelope: Error_Envelope, status: Lookup_Status }
Holonomy_Result :: struct {
	h: Quat,
	twist_rad: f64,
	status: Holonomy_Status,
	lookup: Lookup_Status,
	cycle_len: u32,
	commutator: f64,
	stamp: Three_Cursor_Stamp,
}
Holonomy_Tension_Signal :: struct {
	cycle_len: u32,
	twist_rad: f64,
	commutator: f64,
	status: Holonomy_Status,
	stamp: Three_Cursor_Stamp,
}

Evidence_Direction :: struct { weight: f64, direction: Quat }
Attractor_Config :: struct { evidence_mass, s0, eta, kappa: f64 }
Attractor_Result :: struct { z: Quat, status: Lookup_Status }

MAX_BASE_DIM :: 64
MAX_LOCAL_RANK :: 8
ORBITAL_SCORE_CONTRACT :: u32(0x4f520001)

is_finite_f64 :: #force_inline proc "contextless" (x: f64) -> bool {
	b := transmute(u64)x
	return ((b >> 52) & 0x7ff) != 0x7ff
}

stamp_fresh :: proc "contextless" (certified, current: Three_Cursor_Stamp) -> bool {
	return certified.evidence_baseline_rev == current.evidence_baseline_rev &&
		certified.bound_transport_rev == current.bound_transport_rev &&
		certified.query_cert_rev == current.query_cert_rev &&
		certified.gauge_rev == current.gauge_rev &&
		certified.dependency_digest == current.dependency_digest &&
		certified.score_contract_id == current.score_contract_id
}

