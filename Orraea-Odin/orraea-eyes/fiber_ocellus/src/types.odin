package fiber_ocellus

// ============================================================================
// Project Ocelli Dojutsu — Eye VI: fiber_ocellus (.Fiber_Time = 5)
// Fixed-size, cache-aligned, zero-heap-pointer types (#assert-enforced).
// ============================================================================

PEEL_FACETS   :: 16
AEGIS_DIM     :: 16
FIBER_DIM     :: 4
ROPE_STATES   :: 4
ROPE_TICKS    :: 256
TROP_INF      :: i64(1) << 60
COW_ARENA_CAP :: 2048 // 511 initial + up to ~170 persistent CoW splices (9 nodes each)

NODE_FLAG_VALID          :: u32(1 << 0)
NODE_FLAG_CONTAINS_SCAR  :: u32(1 << 1)
NODE_FLAG_CONTAINS_CLIFF :: u32(1 << 2)

// 192 B (3 cache lines) node inside the O(log N) 4-Field Product Monoid Chrono-Rope.
Chrono_Node :: struct #align(64) {
	trop:       [ROPE_STATES][ROPE_STATES]i64, // 128 B: Lawvere (min, +) toll matrix (w >= 0, TROP_INF = 1<<60)
	write_mask: u64,                           //   8 B: Upstream Lens_Fence causal write union
	consult_or: u64,                           //   8 B: Downstream ConsultsOnly union -> O(log N) first-divergence descent
	min_slack:  i64,                           //   8 B: Minimum decision slack across interval
	trans_map:  [ROPE_STATES]u8,               //   4 B: Noncommutative state map M
	hazard_map: [ROPE_STATES]u8,               //   4 B: Irreversible cliff/scar mask H
	tick_count: u32,                           //   4 B: Span width
	flags:      u32,                           //   4 B: Valid | Contains_Scar | Contains_Cliff
	_pad:       [24]u8,                        //  24 B: Exact 192 B (3 cache lines)
}

#assert(size_of(Chrono_Node) == 192)
#assert(align_of(Chrono_Node) == 64)
#assert(offset_of(Chrono_Node, trop) == 0)
#assert(offset_of(Chrono_Node, write_mask) == 128)
#assert(offset_of(Chrono_Node, consult_or) == 136)
#assert(offset_of(Chrono_Node, min_slack) == 144)
#assert(offset_of(Chrono_Node, trans_map) == 152)
#assert(offset_of(Chrono_Node, hazard_map) == 156)
#assert(offset_of(Chrono_Node, tick_count) == 160)
#assert(offset_of(Chrono_Node, flags) == 164)

Cow_Children :: struct {
	left:  i32,
	right: i32,
}

#assert(size_of(Cow_Children) == 8)

// Persistent Copy-on-Write Chrono-Rope Arena (Hillclimb Rung H4).
// Zero heap allocations; path-copying updates only log2(N)+1 = 9 nodes per splice.
Cow_Chrono_Rope :: struct #align(64) {
	nodes:    [COW_ARENA_CAP]Chrono_Node,
	children: [COW_ARENA_CAP]Cow_Children,
	used:     i32,
	_pad:     [60]u8,
}

Lens_Fence :: struct {
	guard_mask:     u64,
	collapsed_mask: u64,
	authority_mark: u64,
}

#assert(size_of(Lens_Fence) == 24)

Proof_Frontier :: struct #align(64) {
	birth_epoch:   u64,
	hub_mask:      u64,
	fence:         Lens_Fence,
	r_birth_lo:    f64,
	surviving_cnt: u32,
	valid:         bool,
	_pad:          [7]u8,
}

#assert(size_of(Proof_Frontier) == 64)
#assert(align_of(Proof_Frontier) == 64)

// Facet-Peeled Chrono-Freeze Aegis with directed interval normals [n_lo, n_hi].
Chrono_Aegis :: struct #align(64) {
	q0:            [AEGIS_DIM]f64,
	facet_n_lo:    [PEEL_FACETS][AEGIS_DIM]f64,
	facet_n_hi:    [PEEL_FACETS][AEGIS_DIM]f64,
	facet_m_lo:    [PEEL_FACETS]f64,
	facet_winner:  [PEEL_FACETS]u64,
	facet_chall:   [PEEL_FACETS]u64,
	r_rest_lo:     f64,
	r_classic_lo:  f64,
	birth_epoch:   u64,
	lens_guard:    u64,
	lens_collapse: u64,
	hub_mask:      u64,
	dim:           u8,
	facet_count:   u8,
	_pad:          [6]u8,
}

#assert(align_of(Chrono_Aegis) == 64)

// Exact predictive inertia triplet separating Cave-of-Twins identical-base histories.
Inertia_Triplet :: struct {
	p0:       f64,
	p1:       f64,
	p0_prime: f64,
	alpha:    u64,
	beta:     u64,
}

Banach_Status :: enum u8 {
	Certified           = 0,
	Reconstitute_From_H = 1,
	Refused_Non_Finite  = 2,
}

Banach_Cert :: struct {
	status:      Banach_Status,
	polish_used: u8,
	_pad:        [6]u8,
	x_hat:       [FIBER_DIM]f64,
	rho_hi:      f64,
	q_hi:        f64,
	eta_lin:     f64,
	b_inf:       f64,
	br0_hi:      f64,
}

Ray_Status :: enum u8 {
	Active_Facet_Impact    = 0,
	Horizon_Sphere_Reached = 1,
	Refused_Invalid_Ray    = 2,
}

Chrono_Ray_Result :: struct {
	status:      Ray_Status,
	tie_count:   u8,
	_pad:        [6]u8,
	t_impact_lo: f64,
	winner:      u64,
	chall:       u64,
}

Splice_Status :: enum u8 {
	Exact_Splice_Verified   = 0,
	Butterfly_Causal_Refork = 1,
	Err_Negative_Lawvere_Toll = 2,
	Refused_Fence_Or_Bounds = 3,
}

Retro_Splice_Result :: struct {
	status:               Splice_Status,
	first_divergent_tick: i32,
	toll_changed:         bool,
	hazard_changed:       bool,
	_pad:                 [2]u8,
	old_root:             i32,
	new_root:             i32,
	_pad2:                [4]u8,
}

Fate_Status :: enum u8 {
	Valid_Window             = 0,
	Confirmed_Tie            = 1,
	Cost_Quotient_Tick_Stale = 2,
	Refused_Invalid_Interval = 3,
}

Fate_Cost_Window :: struct #align(64) {
	valid_from_tick: u64,
	next_change_lo:  u64,
	winner_idx:      i32,
	tie_count:       u32,
	status:          Fate_Status,
	_pad:            [39]u8,
}

#assert(size_of(Fate_Cost_Window) == 64)
#assert(align_of(Fate_Cost_Window) == 64)

Lyapunov_Status :: enum u8 {
	Infinite_Attractor_Horizon = 0,
	Finite_Horizon             = 1,
	Broken_Now                 = 2,
	Refused_Invalid_Input      = 3,
}

Lyapunov_Result :: struct {
	status:     Lyapunov_Status,
	_pad:       [7]u8,
	h_safe_lo:  u64,
	h_break_hi: u64,
}

Q40_Status :: enum u8 {
	Exact_Rational          = 0,
	Outward_Q40             = 1,
	Q40_Range_Overflow      = 2,
	Refused_Zero_Or_Neg_Den = 3,
}

Q40_Interval :: struct {
	lo_q40: i128,
	hi_q40: i128,
}

#assert(size_of(Q40_Interval) == 32)
