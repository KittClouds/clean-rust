package thist_space

// THIST-SPACE Sprint 1 (attempt thist-space-a001, campaign ginger-kitsune-odin-lab-v01).
// Clean-sheet geometry engine: frozen semantic sphere x hyperbolic structure sidecar,
// parent-relative Moving-Forest Lorentz frames, true Ganea entailment cones, a sparse
// multi-hierarchy registry and exact BCI-00 dyadic arithmetic.
// Authority: proposed. Qualification: HOLD. Exactness before throughput.
// No memory-mapped I/O, no lexical retrieval scoring, no external processes.

Entity_ID    :: distinct u64
Hierarchy_ID :: distinct u32
Frame_ID     :: distinct u32
Revision_ID  :: distinct u64

// Explicit missingness. An absent coordinate is never represented by the origin (1,0,...).
Lookup_Status :: enum u8 {
	Present,
	Absent,
	Cross_Frame_Incomparable,
	Invalid_State,
}

// Three cursors plus the dependency digest and score contract. Equality of the cursors alone
// never implies freshness: stamp_fresh also requires the digest and the contract to match.
Three_Cursor_Stamp :: struct {
	evidence_baseline_rev: u64,
	bound_transport_rev:   u64,
	query_cert_rev:        u64,
	dependency_digest:     [32]u8,
	score_contract_id:     u32,
}

stamp_fresh :: proc "contextless" (certified, current: Three_Cursor_Stamp) -> bool {
	if certified.evidence_baseline_rev != current.evidence_baseline_rev do return false
	if certified.bound_transport_rev != current.bound_transport_rev do return false
	if certified.query_cert_rev != current.query_cert_rev do return false
	if certified.score_contract_id != current.score_contract_id do return false
	return certified.dependency_digest == current.dependency_digest
}

// Error accounting carried by every distance evaluation.
//   local_error_sum      : sum over every matrix-vector product of its relative rounding bound
//                          plus the Lorentz residual of the matrix used (first order).
//   distance_error_bound : first-order absolute bound on the returned distance.
//   used_stable_fallback : the chord formula replaced acosh(-<X,Y>).
//   conditioned          : distance_error_bound <= CONDITIONED_REL * max(1, d).
Error_Envelope :: struct {
	local_error_sum:      f64,
	distance_error_bound: f64,
	used_stable_fallback: bool,
	conditioned:          bool,
}

CONDITIONED_REL :: 1.0e-9

MAX_HYP_DIM :: 8
LORENTZ_N   :: MAX_HYP_DIM + 1

Vec    :: [LORENTZ_N]f64
Mat    :: [LORENTZ_N][LORENTZ_N]f64
Dir    :: [MAX_HYP_DIM]f64
Rot    :: [MAX_HYP_DIM][MAX_HYP_DIM]f64

// A handle to one occurrence of an entity in one frame (forest) of one hierarchy.
Frame_Handle :: struct {
	frame: Frame_ID,
	node:  i32,
}

// Unit roundoff for binary64 and the gamma_n factor of standard error analysis.
U64_ROUNDOFF :: 1.1102230246251565e-16

gamma_n :: #force_inline proc "contextless" (n: int) -> f64 {
	nu := f64(n) * U64_ROUNDOFF
	return nu / (1.0 - nu)
}

is_finite_f64 :: #force_inline proc "contextless" (x: f64) -> bool {
	b := transmute(u64)x
	return (b >> 52) & 0x7ff != 0x7ff
}

// Deterministic generator (splitmix64) shared by the chamber; seeds are part of the gates.
Rng :: struct {
	s: u64,
}

rng_next :: proc "contextless" (r: ^Rng) -> u64 {
	r.s += 0x9e3779b97f4a7c15
	z := r.s
	z = (z ~ (z >> 30)) * 0xbf58476d1ce4e5b9
	z = (z ~ (z >> 27)) * 0x94d049bb133111eb
	return z ~ (z >> 31)
}

// Uniform in [0, 1).
rng_f64 :: proc "contextless" (r: ^Rng) -> f64 {
	return f64(rng_next(r) >> 11) * (1.0 / 9007199254740992.0)
}

rng_range :: proc "contextless" (r: ^Rng, lo, hi: f64) -> f64 {
	return lo + (hi - lo) * rng_f64(r)
}

rng_below :: proc "contextless" (r: ^Rng, n: int) -> int {
	return int(rng_next(r) % u64(n))
}

