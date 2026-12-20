package orbital_space

import "core:math"

MAX_ROLE_KINDS :: 16

// Sprint 2 types are additive; the Sprint 1 API and ORBP01 wire format stay intact.
Astrolabe_Query :: struct {
	base:          []f64,
	fiber:         Quat,
	alpha_base:    f64,
	alpha_fiber:   f64,
	source_id:     u64,
	exclude_source: bool,
}

Astrolabe_Relation :: struct {
	base_map: Local_Ortho_Map,
	has_base_map: bool,
	delta: [64]f64,
	fiber_rotor: Quat,
	departure: Departure_Mode,
}

Astrolabe_Record :: struct {
	id:          u64,
	node:        Node_ID,
	entity:      Entity_ID,
	source_id:   u64,
	fiber_index: u32,
	kind:        Fiber_Kind,
	base:        []f64,
	fiber:       Quat,
}

Astrolabe_Hit :: struct {
	record_index: u32,
	id:           u64,
	score:        f64,
	base_score:   f64,
	fiber_score:  f64,
	has_tension:  bool,
	tension:      Holonomy_Tension_Signal,
}

Astrolabe_Additive_Workspace :: struct {
	seed_hits:   []Astrolabe_Hit,
	rerank_hits: []Astrolabe_Hit,
	route_hits:  []Recruitment_Hit,
	evidence:    []Evidence_Direction,
}

Search_Counters :: struct {
	items_seen:       u32,
	items_scored:     u32,
	items_skipped:    u32,
	cells_visited:    u32,
	cells_pruned:     u32,
	false_exclusions: u32,
}

Search_Result :: struct {
	count:   int,
	status:  Lookup_Status,
	counters: Search_Counters,
}

Astrolabe_Consensus_Result :: struct {
	primary: Attractor_Result,
	alternate: Attractor_Result,
	coherence: f64,
	has_tension: bool,
	tension: Holonomy_Tension_Signal,
}

Role_Lift_Model :: struct {
	dim: u32,
	rank: u32,
	projection: [4][MAX_QUOTIENT_DIM]f64,
	rms_role_norm: f64,
}

Orbit_Cell :: struct {
	base_center: []f64,
	base_lower:  []f64,
	base_upper:  []f64,
	base_radius: f64,
	fiber_center: Quat,
	fiber_radius: f64,
	fiber_lower: [4]f64,
	fiber_upper: [4]f64,
	first_member: u32,
	member_count: u32,
}

Orbit_Bound_Work :: struct {
	cell_index: u32,
	upper_bound: f64,
}

Sextant_Index :: struct {
	dim: u32,
	records: []Astrolabe_Record,
	cells: []Orbit_Cell,
	members: []u32,
}

Sextant_Workspace :: struct {
	cell_order: []Orbit_Bound_Work,
	top_hits: []Astrolabe_Hit,
}

U1_Candidate :: struct { id: u64, re, im: f64 }

Departure_Mode :: enum u8 { Target, Pure_Departure, Chord_Difference }

Astrolabe_Weight_Status :: enum u8 {
	Feasible_Mediant,
	Linear_Infeasible_Full_Pool,
	Two_Stage_Orbit_Lock,
	Invalid,
}

Full_Pool_Weights :: struct {
	lambda_min: f64,
	lambda_max: f64,
	lambda_star: f64,
	alpha_base: f64,
	alpha_fiber: f64,
	status: Astrolabe_Weight_Status,
}

Gap_Observation :: struct {
	base_gap: f64,
	fiber_gap: f64,
}

unit_vector_f64 :: proc "contextless" (values: []f64) -> bool {
	if len(values)==0 do return false
	norm2:=0.0
	for value in values { if !is_finite_f64(value) do return false; norm2+=value*value }
	return is_finite_f64(norm2) && math.abs(norm2-1)<=1.0e-10
}


